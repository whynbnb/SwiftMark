import Foundation

private let VM_MEMORY_APPLICATION_SPECIFIC_1: Int32 = 240

private func swiftVMMakeTag(_ tag: Int32) -> Int32 {
    return tag << 24
}

// MARK: - Atomic helpers (backed by CMemmark/swift_atomic.c)

final class AtomicBool: @unchecked Sendable {
    let ptr: OpaquePointer

    init(_ value: Bool = false) {
        ptr = swift_atomic_bool_create(value)
    }

    deinit {
        swift_atomic_bool_destroy(ptr)
    }

    var value: Bool {
        get { swift_atomic_bool_get(ptr) }
        set { swift_atomic_bool_set(ptr, newValue) }
    }
}

final class AtomicInt: @unchecked Sendable {
    let ptr: OpaquePointer

    init(_ value: Int32 = 0) {
        ptr = swift_atomic_int_create(value)
    }

    deinit {
        swift_atomic_int_destroy(ptr)
    }

    var value: Int32 { swift_atomic_int_get(ptr) }

    func setIfZero(_ value: Int32) {
        swift_atomic_int_set_if_zero(ptr, value)
    }
}

struct DiskTestResult {
    let kind: TestKind
    let isRead: Bool
    let mbps: Float
    let iops: Float
    let blockSize: UInt64
}

@MainActor
class DiskBenchmarkEngine: ObservableObject {
    @Published var isRunning = false
    @Published var progressMessage = ""
    @Published var progressPercent = 0
    @Published var errorMessage: String?
    @Published var results: [String: DiskTestResult] = [:]

    private var _stopped = false
    private var task: Task<Void, Never>?
    private var stoppedFlag: AtomicBool?

    struct Config {
        var kind: TestKind = .all
        var iteration: Int = 5
        var testSizeMiB: UInt64 = 1024
        var seqQD: Int = 8
        var randomQD: Int = 64
        var isRandom: Bool = true
        var interval: Int = 5
        var duration: Int = 5
        var path: String = "/tmp"
    }

    var config = Config()

    func start(kind: TestKind) {
        guard !isRunning else { return }
        config.kind = kind
        isRunning = true
        _stopped = false
        errorMessage = nil
        progressMessage = ""

        // Only clear the results for the test being run. "All" clears everything.
        if kind == .all {
            results.removeAll()
        } else {
            results.removeValue(forKey: "\(kind.rawValue)-read")
            results.removeValue(forKey: "\(kind.rawValue)-write")
        }

        let stopped = AtomicBool(false)
        stoppedFlag = stopped

        let cfg = config

        task = Task { [weak self] in
            await self?.runBenchmark(cfg: cfg, stopped: stopped)
            await MainActor.run {
                self?.stoppedFlag = nil
                self?.isRunning = false
                if self?.errorMessage == nil {
                    self?.progressMessage = L10n.t("Done")
                }
            }
        }
    }

    func stop() {
        _stopped = true
        stoppedFlag?.value = true
        task?.cancel()
    }

    /// Clears results whose labels depend on the selected queue depth.
    func resetResults() {
        guard !isRunning else { return }
        results.removeAll()
    }

    private var isStopped: Bool { _stopped }

    private func runBenchmark(cfg: Config, stopped: AtomicBool) async {
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "measuring storage performance")
        defer { ProcessInfo.processInfo.endActivity(activity) }

        let allTests: [TestKind] = cfg.kind == .all
            ? [.seqQT, .seq, .rnd4kQT, .rnd4k]
            : [cfg.kind]

        let miB: UInt64 = 1024 * 1024
        let testSize = cfg.testSizeMiB * miB

        // Preflight: the volume must be writable and large enough for the test file.
        let (freeSpace, isWritable): (UInt64?, Bool) =
            await withCheckedContinuation { (continuation: CheckedContinuation<(UInt64?, Bool), Never>) in
                DispatchQueue.global(qos: .userInitiated).async {
                    let fm = FileManager.default
                    let writable = fm.isWritableFile(atPath: cfg.path)
                    let attrs = try? fm.attributesOfFileSystem(forPath: cfg.path)
                    let free = (attrs?[FileAttributeKey.systemFreeSize] as? NSNumber)?.uint64Value
                    continuation.resume(returning: (free, writable))
                }
            }

        guard isWritable else {
            errorMessage = L10n.t("The selected volume is not writable.")
            return
        }
        if let freeSpace, freeSpace < testSize + 64 * miB {
            errorMessage = L10n.t("Not enough free space on the selected volume.")
            return
        }

        let needsRandom = allTests.contains { $0 == .rnd4kQT || $0 == .rnd4k }
        let wireError = await withCheckedContinuation { (continuation: CheckedContinuation<Int32, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let result = DiskBenchmarkRunner.wire(testSize: testSize, isRandom: needsRandom)
                continuation.resume(returning: result)
            }
        }

        defer {
            DiskBenchmarkRunner.unwire()
        }

        guard wireError == 0 else {
            errorMessage = L10n.t("Failed to allocate the test buffer.")
            return
        }

        for kind in allTests {
            guard !isStopped, errorMessage == nil else { break }

            let blockSize: UInt64 = (kind == .seqQT || kind == .seq) ? miB : 4 * 1024
            let isRandom = (kind == .rnd4kQT || kind == .rnd4k)
            let qd: Int = (kind == .seqQT) ? cfg.seqQD : (kind == .rnd4kQT) ? cfg.randomQD : 1

            for isRead in [true, false] {
                guard !isStopped, errorMessage == nil else { break }

                sendProgress(kind: kind, isRead: isRead, preparing: true, run: 0, of: 0, cfg: cfg)

                let warmedUp = await warmup(path: cfg.path, stopped: stopped)
                guard warmedUp else {
                    if !isStopped {
                        errorMessage = L10n.t("Failed to write the test file.")
                    }
                    break
                }
                guard !isStopped else { break }

                var mbpsScores: [Float] = []
                var iopsScores: [Float] = []

                let testFilePath = VolumeManager.testFilePath(for: cfg.path)

                let prepare = await withCheckedContinuation { (continuation: CheckedContinuation<DiskPrepareOutcome, Never>) in
                    DispatchQueue.global(qos: .userInitiated).async {
                        let outcome = DiskBenchmarkRunner.prepare(
                            path: testFilePath,
                            testSize: testSize,
                            isRead: isRead,
                            fillRandom: cfg.isRandom
                        )
                        continuation.resume(returning: outcome)
                    }
                }

                guard prepare.fd >= 0 else {
                    errorMessage = String(format: L10n.t("Failed to prepare the test file (error %d)."), prepare.error)
                    break
                }

                for run in 1...cfg.iteration {
                    guard !isStopped, errorMessage == nil else { break }
                    sendProgress(kind: kind, isRead: isRead, preparing: false, run: run, of: cfg.iteration, cfg: cfg)

                    let outcome = await withCheckedContinuation { (continuation: CheckedContinuation<DiskTestOutcome, Never>) in
                        DispatchQueue.global(qos: .userInitiated).async {
                            let result = DiskBenchmarkRunner.test(
                                fd: prepare.fd,
                                testSize: testSize,
                                blockSize: blockSize,
                                qd: qd,
                                isRead: isRead,
                                isRandom: isRandom,
                                duration: cfg.duration,
                                stopped: stopped
                            )
                            continuation.resume(returning: result)
                        }
                    }

                    if outcome.error != 0 {
                        errorMessage = String(format: L10n.t("I/O error (error %d)."), outcome.error)
                        break
                    }

                    if !isStopped {
                        mbpsScores.append(outcome.mbps)
                        iopsScores.append(outcome.iops)
                    }

                    // Re-shuffle random offsets between iterations (matching ObjC).
                    if isRandom {
                        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                            DispatchQueue.global(qos: .userInitiated).async {
                                DiskBenchmarkRunner.shuffleRandomOffsets()
                                continuation.resume()
                            }
                        }
                    }

                    // Before each write iteration, refill the wired buffer with new data.
                    if !isRead {
                        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                            DispatchQueue.global(qos: .userInitiated).async {
                                DiskBenchmarkRunner.fillWired(random: cfg.isRandom)
                                continuation.resume()
                            }
                        }
                    }
                }

                // cleanup: close and delete file
                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    DispatchQueue.global(qos: .userInitiated).async {
                        DiskBenchmarkRunner.cleanup(fd: prepare.fd, path: testFilePath, isWrite: !isRead)
                        continuation.resume()
                    }
                }

                if !isStopped, errorMessage == nil, !mbpsScores.isEmpty {
                    let finalMbps = mbpsScores.median
                    let finalIops = iopsScores.median
                    let key = "\(kind.rawValue)-\(isRead ? "read" : "write")"
                    let result = DiskTestResult(kind: kind, isRead: isRead, mbps: finalMbps, iops: finalIops, blockSize: blockSize)
                    results[key] = result
                }

                if !isStopped, errorMessage == nil, cfg.interval > 0 {
                    await waitInterval(cfg.interval)
                }
            }
        }
    }

    private func warmup(path: String, stopped: AtomicBool) async -> Bool {
        for i in 0..<30 {
            if isStopped || stopped.value { return !isStopped }
            if i == 0 || i == 15 {
                let ok = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                    DispatchQueue.global(qos: .userInitiated).async {
                        let fm = FileManager.default
                        guard fm.isWritableFile(atPath: path) else {
                            continuation.resume(returning: false)
                            return
                        }
                        let warmupPath = VolumeManager.testFilePath(for: path)
                        var byte: UInt8 = UInt8(truncatingIfNeeded: arc4random())
                        let data = Data(bytes: &byte, count: 1)
                        do {
                            try data.write(to: URL(fileURLWithPath: warmupPath))
                            try? fm.removeItem(atPath: warmupPath)
                            continuation.resume(returning: true)
                        } catch {
                            continuation.resume(returning: false)
                        }
                    }
                }
                if !ok { return false }
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        return true
    }

    private func waitInterval(_ seconds: Int) async {
        for s in stride(from: seconds, through: 1, by: -1) {
            guard !isStopped else { break }
            progressMessage = "\(L10n.t("Interval")) \(s)/\(seconds) \(L10n.t("second"))"
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
    }

    private func sendProgress(kind: TestKind, isRead: Bool, preparing: Bool, run: Int, of: Int, cfg: Config) {
        let rw = isRead ? L10n.t("Read") : L10n.t("Write")
        let seq = L10n.t("Sequential")
        let rnd = L10n.t("Random")
        let kindStr: String
        switch kind {
        case .seqQT: kindStr = "\(seq) \(rw) QD\(cfg.seqQD)"
        case .seq: kindStr = "\(seq) \(rw) QD1"
        case .rnd4kQT: kindStr = "\(rnd) \(rw) QD\(cfg.randomQD)"
        case .rnd4k: kindStr = "\(rnd) \(rw) QD1"
        case .all: kindStr = "\(rw)"
        }
        if preparing {
            progressMessage = "\(L10n.t("Preparing")) \(kindStr)..."
        } else {
            progressMessage = "\(kindStr) [\(run)/\(of)]"
            progressPercent = of > 0 ? 100 * run / of : 0
        }
    }
}

// MARK: - Low-level benchmark runner (all calls on background thread)

private struct DiskPrepareOutcome {
    let fd: Int32
    let error: Int32
}

private struct DiskTestOutcome {
    let mbps: Float
    let iops: Float
    let error: Int32
}

private enum DiskBenchmarkRunner {

    private static let kiB: UInt64 = 1024
    private static let mbDivisor: Double = 1_000_000.0
    // A larger buffer gives each thread independent data slices, which avoids
    // hammering one cache-resident block and reduces SSD dedup/compression
    // effects on write tests.
    private static let wiredSize: UInt64 = 8 * 1024 * 1024 // 8 MiB

    // MARK: - Wire/Unwire memory

    // These buffers are set up before the worker threads start and torn down
    // after they are joined, so access is externally serialized by the engine.
    nonisolated(unsafe) private static var wiredMemory: UnsafeMutableRawPointer?
    nonisolated(unsafe) private static var randomSegmentMemory: UnsafeMutablePointer<UInt32>?
    nonisolated(unsafe) private static var randomSegSize: Int = 0

    static func wire(testSize: UInt64, isRandom: Bool) -> Int32 {
        unwire()

        let prot = PROT_READ | PROT_WRITE
        let flags = MAP_ANON | MAP_PRIVATE
        let tag1 = swiftVMMakeTag(VM_MEMORY_APPLICATION_SPECIFIC_1)
        let tag2 = swiftVMMakeTag(VM_MEMORY_APPLICATION_SPECIFIC_1 + 1)

        if isRandom {
            let segCount = Int(testSize / (4 * kiB))
            randomSegSize = segCount * MemoryLayout<UInt32>.size
            if randomSegSize > 0 {
                let rawPtr = mmap(nil, randomSegSize, prot, flags, tag1, 0)
                if rawPtr == MAP_FAILED || rawPtr == nil {
                    randomSegSize = 0
                    return ENOMEM
                }
                let rs = rawPtr!.assumingMemoryBound(to: UInt32.self)
                randomSegmentMemory = rs
                if mlock(rs, randomSegSize) != 0 {
                    let e = errno
                    unwire()
                    return e == 0 ? ENOMEM : e
                }
                for i in 0..<segCount { rs[i] = UInt32(i) }
                shuffleOffsets(rs, count: segCount)
            }
        }

        let wiredRawPtr = mmap(nil, Int(wiredSize), prot, flags, tag2, 0)
        if wiredRawPtr == MAP_FAILED || wiredRawPtr == nil {
            unwire()
            return ENOMEM
        }
        wiredMemory = wiredRawPtr
        if mlock(wiredRawPtr!, Int(wiredSize)) != 0 {
            let e = errno
            unwire()
            return e == 0 ? ENOMEM : e
        }

        return 0
    }

    static func unwire() {
        if let w = wiredMemory, w != MAP_FAILED {
            munlock(w, Int(wiredSize))
            munmap(w, Int(wiredSize))
            wiredMemory = nil
        }
        if let rs = randomSegmentMemory, randomSegSize > 0 {
            munlock(rs, randomSegSize)
            munmap(rs, randomSegSize)
            randomSegmentMemory = nil
            randomSegSize = 0
        }
    }

    static func fillWired(random: Bool) {
        guard let w = wiredMemory, w != MAP_FAILED else { return }
        if random {
            arc4random_buf(w, Int(wiredSize))
        } else {
            bzero(w, Int(wiredSize))
        }
    }

    static func shuffleRandomOffsets() {
        guard let rs = randomSegmentMemory, randomSegSize > 0 else { return }
        let count = randomSegSize / MemoryLayout<UInt32>.size
        shuffleOffsets(rs, count: count)
    }

    // MARK: - Prepare (open file, same as ObjC prepare)

    static func prepare(path: String, testSize: UInt64, isRead: Bool, fillRandom: Bool) -> DiskPrepareOutcome {
        unlink(path)

        fillWired(random: fillRandom)

        var fst = fstore_t()
        fst.fst_flags = UInt32(F_ALLOCATECONTIG | F_ALLOCATEALL)
        fst.fst_posmode = F_PEOFPOSMODE
        fst.fst_offset = 0
        fst.fst_length = off_t(testSize)

        if isRead {
            let writeFd = open(path, O_CREAT | O_EXCL | O_RDWR, S_IRUSR | S_IWUSR)
            guard writeFd >= 0 else { return DiskPrepareOutcome(fd: -1, error: errno) }
            _ = fcntl(writeFd, F_PREALLOCATE, &fst)
            _ = fcntl(writeFd, F_NOCACHE, 1)

            var writeError: Int32 = 0
            if let w = wiredMemory, w != MAP_FAILED {
                let segments = Int(testSize / wiredSize)
                for s in 0..<segments {
                    let written = pwrite(writeFd, w, Int(wiredSize), off_t(s) * off_t(wiredSize))
                    if written != ssize_t(wiredSize) {
                        writeError = written == -1 ? errno : EIO
                        break
                    }
                }
                let tail = Int(testSize % wiredSize)
                if writeError == 0, tail > 0 {
                    let written = pwrite(writeFd, w, tail, off_t(segments) * off_t(wiredSize))
                    if written != ssize_t(tail) {
                        writeError = written == -1 ? errno : EIO
                    }
                }
            } else {
                writeError = ENOMEM
            }
            close(writeFd)

            if writeError != 0 {
                unlink(path)
                return DiskPrepareOutcome(fd: -1, error: writeError)
            }

            let readFd = open(path, O_RDONLY)
            guard readFd >= 0 else {
                let e = errno
                unlink(path)
                return DiskPrepareOutcome(fd: -1, error: e)
            }
            _ = fcntl(readFd, F_RDAHEAD, 0)
            _ = fcntl(readFd, F_NOCACHE, 1)
            return DiskPrepareOutcome(fd: readFd, error: 0)
        } else {
            let fd = open(path, O_CREAT | O_EXCL | O_RDWR, S_IRUSR | S_IWUSR)
            guard fd >= 0 else { return DiskPrepareOutcome(fd: -1, error: errno) }
            // F_PREALLOCATE is best-effort; some file systems do not support it.
            _ = fcntl(fd, F_PREALLOCATE, &fst)
            _ = fcntl(fd, F_NOCACHE, 1)
            return DiskPrepareOutcome(fd: fd, error: 0)
        }
    }

    // MARK: - Cleanup (close file, delete, same as ObjC cleanup)

    static func cleanup(fd: Int32, path: String, isWrite: Bool) {
        if fd >= 0 {
            if isWrite {
                lseek(fd, 0, SEEK_SET)
                ftruncate(fd, 0)
            }
            close(fd)
            usleep(1_000_000)
        }
        unlink(path)
    }

    // MARK: - Test (run I/O benchmark with open fd, same as ObjC testWithQD)

    static func test(fd: Int32, testSize: UInt64, blockSize: UInt64, qd: Int, isRead: Bool, isRandom: Bool, duration: Int, stopped: AtomicBool) -> DiskTestOutcome {
        guard let wired = wiredMemory, wired != MAP_FAILED else {
            return DiskTestOutcome(mbps: 0, iops: 0, error: ENOMEM)
        }

        let segments = Int(testSize / blockSize)
        guard segments > 0 else {
            return DiskTestOutcome(mbps: 0, iops: 0, error: EINVAL)
        }

        let atomicCounter = swift_atomic_counter_create()
        defer { swift_atomic_counter_destroy(atomicCounter) }

        var timeBaseInfo = mach_timebase_info_data_t()
        mach_timebase_info(&timeBaseInfo)
        let timebase = Double(timeBaseInfo.numer) / Double(timeBaseInfo.denom)

        let timedOut = AtomicBool(false)
        let threadError = AtomicInt(0)

        var timer: DispatchSourceTimer? = nil
        if duration > 0 {
            timer = DispatchSource.makeTimerSource(queue: .global())
            timer?.schedule(deadline: .now() + Double(duration))
            timer?.setEventHandler {
                timedOut.value = true
            }
            timer?.resume()
        }

        let start = mach_absolute_time()

        var threads: [pthread_t?] = []
        var threadInfoPtrs: [UnsafeMutablePointer<DiskThreadInfo>] = []

        for index in 0..<qd {
            let infoPtr = UnsafeMutablePointer<DiskThreadInfo>.allocate(capacity: 1)
            infoPtr.initialize(to: DiskThreadInfo(
                fd: fd, wired: wired, wiredSize: wiredSize,
                blockSize: blockSize, atomicCounter: atomicCounter,
                segments: segments, isRead: isRead,
                isRandom: isRandom, randomSegments: randomSegmentMemory,
                timedOut: timedOut.ptr, stopped: stopped.ptr,
                threadError: threadError.ptr,
                threadIndex: index, queueDepth: qd
            ))
            threadInfoPtrs.append(infoPtr)
        }

        var createError: Int32 = 0
        for infoPtr in threadInfoPtrs {
            var thread: pthread_t?
            let result = pthread_create(&thread, nil, diskTestThread, infoPtr)
            if result != 0 {
                createError = result
                break
            }
            threads.append(thread)
        }

        for thread in threads {
            if let t = thread { pthread_join(t, nil) }
        }

        for ptr in threadInfoPtrs { ptr.deallocate() }

        let end = mach_absolute_time()
        timer?.cancel()

        if !isRead {
            // Flush after timing so committing the drive cache does not get
            // charged to the measured throughput, especially for short tests
            // that finish a single pass well before the duration limit.
            // fsync() does not necessarily flush the drive's volatile cache.
            // F_FULLFSYNC asks the device to commit the data to stable storage.
            if fcntl(fd, F_FULLFSYNC) != 0 {
                _ = fsync(fd)
            }
        }

        if createError != 0 {
            return DiskTestOutcome(mbps: 0, iops: 0, error: createError)
        }
        if threadError.value != 0 {
            return DiskTestOutcome(mbps: 0, iops: 0, error: threadError.value)
        }

        let elapsed = end - start
        let seconds = Double(elapsed) * timebase / 1_000_000_000.0
        guard seconds > 0 else {
            return DiskTestOutcome(mbps: 0, iops: 0, error: EIO)
        }

        let actualSegCount = min(Int(swift_atomic_counter_get(atomicCounter)), segments)
        let testedSize = UInt64(actualSegCount) * blockSize
        let mbps = Float(Double(testedSize) / seconds / mbDivisor)
        let iops = Float(Double(actualSegCount) / seconds)

        return DiskTestOutcome(mbps: mbps, iops: iops, error: 0)
    }

    // MARK: - Helpers

    private static func shuffleOffsets(_ offsets: UnsafeMutablePointer<UInt32>, count: Int) {
        guard count > 1 else { return }
        for i in stride(from: count - 1, through: 1, by: -1) {
            let j = Int(arc4random_uniform(UInt32(i + 1)))
            let tmp = offsets[j]
            offsets[j] = offsets[i]
            offsets[i] = tmp
        }
    }
}

// MARK: - C bridges

@_silgen_name("swift_atomic_counter_create")
func swift_atomic_counter_create() -> OpaquePointer

@_silgen_name("swift_atomic_counter_destroy")
func swift_atomic_counter_destroy(_ ptr: OpaquePointer)

@_silgen_name("swift_atomic_counter_increment")
func swift_atomic_counter_increment(_ ptr: OpaquePointer) -> Int

@_silgen_name("swift_atomic_counter_get")
func swift_atomic_counter_get(_ ptr: OpaquePointer) -> Int

@_silgen_name("swift_atomic_bool_create")
func swift_atomic_bool_create(_ value: Bool) -> OpaquePointer

@_silgen_name("swift_atomic_bool_destroy")
func swift_atomic_bool_destroy(_ ptr: OpaquePointer)

@_silgen_name("swift_atomic_bool_set")
func swift_atomic_bool_set(_ ptr: OpaquePointer, _ value: Bool)

@_silgen_name("swift_atomic_bool_get")
func swift_atomic_bool_get(_ ptr: OpaquePointer) -> Bool

@_silgen_name("swift_atomic_int_create")
func swift_atomic_int_create(_ value: Int32) -> OpaquePointer

@_silgen_name("swift_atomic_int_destroy")
func swift_atomic_int_destroy(_ ptr: OpaquePointer)

@_silgen_name("swift_atomic_int_set_if_zero")
func swift_atomic_int_set_if_zero(_ ptr: OpaquePointer, _ value: Int32)

@_silgen_name("swift_atomic_int_get")
func swift_atomic_int_get(_ ptr: OpaquePointer) -> Int32

private struct DiskThreadInfo {
    var fd: Int32
    var wired: UnsafeMutableRawPointer
    var wiredSize: UInt64
    var blockSize: UInt64
    var atomicCounter: OpaquePointer
    var segments: Int
    var isRead: Bool
    var isRandom: Bool
    var randomSegments: UnsafeMutablePointer<UInt32>?
    var timedOut: OpaquePointer
    var stopped: OpaquePointer
    var threadError: OpaquePointer
    var threadIndex: Int
    var queueDepth: Int
}

private func diskTestThread(_ arg: UnsafeMutableRawPointer) -> UnsafeMutableRawPointer? {
    let infoPtr = arg.assumingMemoryBound(to: DiskThreadInfo.self)
    let info = infoPtr.pointee
    let slotCount = max(1, Int(info.wiredSize / info.blockSize))
    let slotsPerThread = max(1, slotCount / info.queueDepth)
    var localOp = 0

    while true {
        if swift_atomic_bool_get(info.stopped) || swift_atomic_bool_get(info.timedOut) {
            break
        }

        let s = Int(swift_atomic_counter_increment(info.atomicCounter))
        if s >= info.segments { break }

        var offset: UInt64 = UInt64(s)
        if info.isRandom, let rs = info.randomSegments {
            offset = UInt64(rs[s])
        }

        // Give every thread a disjoint slice partition when the buffer has
        // enough slices, and rotate within that partition so concurrent
        // threads do not share cache lines. When QD exceeds the slice count
        // some sharing is unavoidable.
        let slot: Int
        if info.queueDepth <= slotCount {
            slot = info.threadIndex * slotsPerThread + (localOp % slotsPerThread)
        } else {
            slot = info.threadIndex % slotCount
        }
        localOp &+= 1
        let buffer = info.wired.advanced(by: slot * Int(info.blockSize))

        let fileOffset = off_t(offset * info.blockSize)
        let ss: ssize_t
        if info.isRead {
            ss = pread(info.fd, buffer, Int(info.blockSize), fileOffset)
        } else {
            ss = pwrite(info.fd, buffer, Int(info.blockSize), fileOffset)
        }

        if ss < ssize_t(info.blockSize) {
            let error: Int32 = ss == -1 ? errno : EIO
            swift_atomic_int_set_if_zero(info.threadError, error)
            break
        }
    }
    return nil
}
