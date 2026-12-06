import Foundation

private let VM_MEMORY_APPLICATION_SPECIFIC_1: Int32 = 240

private func swiftVMMakeTag(_ tag: Int32) -> Int32 {
    return tag << 24
}

/// Wraps a raw pointer so it can be captured by `@Sendable` closures.
/// The benchmark engine guarantees the pointed-to memory outlives the work.
private struct UnsafeSendable<T>: @unchecked Sendable {
    let value: T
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
    @Published var results: [String: DiskTestResult] = [:]

    private var _stopped = false
    private var task: Task<Void, Never>?
    private var stoppedPtr: UnsafeMutablePointer<Bool>?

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
        results.removeAll()

        let ptr = UnsafeMutablePointer<Bool>.allocate(capacity: 1)
        ptr.initialize(to: false)
        stoppedPtr = ptr

        let cfg = config

        task = Task { [weak self] in
            await self?.runBenchmark(cfg: cfg, stoppedPtr: ptr)
            ptr.deallocate()
            await MainActor.run {
                self?.stoppedPtr = nil
                self?.isRunning = false
                self?.progressMessage = L10n.t("Done")
            }
        }
    }

    func stop() {
        _stopped = true
        stoppedPtr?.pointee = true
        task?.cancel()
    }

    private var isStopped: Bool { _stopped }

    private func runBenchmark(cfg: Config, stoppedPtr: UnsafeMutablePointer<Bool>) async {
        let stopped = UnsafeSendable(value: stoppedPtr)
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "measuring storage performance")
        defer { ProcessInfo.processInfo.endActivity(activity) }

        let allTests: [TestKind] = cfg.kind == .all
            ? [.seqQT, .seq, .rnd4kQT, .rnd4k]
            : [cfg.kind]

        let kiB: UInt64 = 1024
        let miB: UInt64 = 1024 * 1024

        // Wire memory once at the beginning (1 MiB wired buffer for I/O, random offset table)
        // This matches ObjC: initWithAttributes calls wire() once
        let testSize = cfg.testSizeMiB * miB
        // Need random offsets for any 4K test kind
        let needsRandom = allTests.contains { $0 == .rnd4kQT || $0 == .rnd4k }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                DiskBenchmarkRunner.wire(testSize: testSize, isRandom: needsRandom)
                continuation.resume()
            }
        }

        defer {
            DiskBenchmarkRunner.unwire()
        }

        for kind in allTests {
            guard !isStopped else { break }

            let blockSize: UInt64 = (kind == .seqQT || kind == .seq) ? miB : 4 * kiB
            let isRandom = (kind == .rnd4kQT || kind == .rnd4k)
            let qd: Int = (kind == .seqQT) ? cfg.seqQD : (kind == .rnd4kQT) ? cfg.randomQD : 1

            for isRead in [true, false] {
                guard !isStopped else { break }
                sendProgress(kind: kind, isRead: isRead, preparing: true, run: 0, of: 0, cfg: cfg)
                await warmup(path: cfg.path)
                guard !isStopped else { break }

                var mbpsScores: [Float] = []
                var iopsScores: [Float] = []

                let testFilePath = VolumeManager.testFilePath(for: cfg.path)
                guard !isStopped else { break }

                // prepare: create and open the test file (once per read/write test)
                // matching ObjC: prepare opens the file, test runs multiple iterations
                let fd = await withCheckedContinuation { (continuation: CheckedContinuation<Int32, Never>) in
                    DispatchQueue.global(qos: .userInitiated).async {
                        let fd = DiskBenchmarkRunner.prepare(
                            path: testFilePath,
                            testSize: testSize,
                            isRead: isRead,
                            fillRandom: cfg.isRandom
                        )
                        continuation.resume(returning: fd)
                    }
                }

                guard fd >= 0 else { break }

                for run in 1...cfg.iteration {
                    guard !isStopped else { break }
                    sendProgress(kind: kind, isRead: isRead, preparing: false, run: run, of: cfg.iteration, cfg: cfg)

                    let (mbps, iops) = await withCheckedContinuation { continuation in
                        DispatchQueue.global(qos: .userInitiated).async {
                            let result = DiskBenchmarkRunner.test(
                                fd: fd,
                                testSize: testSize,
                                blockSize: blockSize,
                                qd: qd,
                                isRead: isRead,
                                isRandom: isRandom,
                                duration: cfg.duration,
                                stopped: stopped.value
                            )
                            continuation.resume(returning: result)
                        }
                    }

                    if !isStopped {
                        mbpsScores.append(mbps)
                        iopsScores.append(iops)
                    }

                    // Re-shuffle random offsets between iterations (matching ObjC)
                    if isRandom {
                        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                            DispatchQueue.global(qos: .userInitiated).async {
                                DiskBenchmarkRunner.shuffleRandomOffsets()
                                continuation.resume()
                            }
                        }
                    }

                    // Before each write iteration, refill wired buffer with new random data
                    // (matching ObjC: fillValues called before each write iteration)
                    if !isRead {
                        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                            DispatchQueue.global(qos: .userInitiated).async {
                                DiskBenchmarkRunner.fillWired(random: cfg.isRandom)
                                continuation.resume()
                            }
                        }
                    }
                }

                // cleanup: close and delete file (matching ObjC: cleanup after read/write)
                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    DispatchQueue.global(qos: .userInitiated).async {
                        DiskBenchmarkRunner.cleanup(fd: fd, path: testFilePath, isWrite: !isRead)
                        continuation.resume()
                    }
                }

                if !isStopped && !mbpsScores.isEmpty {
                    let finalMbps = mbpsScores.median
                    let finalIops = iopsScores.median
                    let key = "\(kind.rawValue)-\(isRead ? "read" : "write")"
                    let result = DiskTestResult(kind: kind, isRead: isRead, mbps: finalMbps, iops: finalIops, blockSize: blockSize)
                    results[key] = result
                }

                if !isStopped && cfg.interval > 0 {
                    await waitInterval(cfg.interval)
                }
            }
        }
    }

    private func warmup(path: String) async {
        let fm = FileManager.default
        for i in 0..<30 {
            guard !isStopped else { return }
            if i == 0 || i == 15 {
                if fm.isWritableFile(atPath: path) {
                    let warmupPath = VolumeManager.testFilePath(for: path)
                    var byte: UInt8 = UInt8(truncatingIfNeeded: arc4random())
                    let data = Data(bytes: &byte, count: 1)
                    try? data.write(to: URL(fileURLWithPath: warmupPath))
                    try? fm.removeItem(atPath: warmupPath)
                }
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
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

private enum DiskBenchmarkRunner {

    private static let kiB: UInt64 = 1024
    private static let miB: UInt64 = 1024 * 1024
    private static let mbDivisor: Double = 1_000_000.0
    private static let wiredSize: UInt64 = 1 * 1024 * 1024 // 1 MiB

    // MARK: - Wire/Unwire memory

    // These buffers are set up before the worker threads start and torn down
    // after they are joined, so access is externally serialized by the engine.
    nonisolated(unsafe) private static var wiredMemory: UnsafeMutableRawPointer?
    nonisolated(unsafe) private static var randomSegmentMemory: UnsafeMutablePointer<UInt32>?
    nonisolated(unsafe) private static var randomSegSize: Int = 0

    static func wire(testSize: UInt64, isRandom: Bool) {
        let prot = PROT_READ | PROT_WRITE
        let flags = MAP_ANON | MAP_PRIVATE
        let tag1 = swiftVMMakeTag(VM_MEMORY_APPLICATION_SPECIFIC_1)
        let tag2 = swiftVMMakeTag(VM_MEMORY_APPLICATION_SPECIFIC_1 + 1)

        if isRandom {
            let segCount = Int(testSize / (4 * kiB))
            randomSegSize = segCount * MemoryLayout<UInt32>.size
            let rawPtr = mmap(nil, randomSegSize, prot, flags, tag1, 0)
            if rawPtr == MAP_FAILED || rawPtr == nil {
                randomSegmentMemory = nil
                randomSegSize = 0
            } else {
                let rs = rawPtr!.assumingMemoryBound(to: UInt32.self)
                randomSegmentMemory = rs
                mlock(rs, randomSegSize)
                for i in 0..<segCount { rs[i] = UInt32(i) }
                shuffleOffsets(rs, count: segCount)
            }
        }

        let wiredRawPtr = mmap(nil, Int(wiredSize), prot, flags, tag2, 0)
        if wiredRawPtr == MAP_FAILED || wiredRawPtr == nil {
            wiredMemory = nil
        } else {
            wiredMemory = wiredRawPtr
            mlock(wiredRawPtr!, Int(wiredSize))
        }
    }

    static func unwire() {
        if let w = wiredMemory, w != MAP_FAILED {
            munlock(w, Int(wiredSize))
            munmap(w, Int(wiredSize))
            wiredMemory = nil
        }
        if let rs = randomSegmentMemory, rs != UnsafeMutablePointer<UInt32>(bitPattern: -1) {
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
        guard let rs = randomSegmentMemory, rs != UnsafeMutablePointer<UInt32>(bitPattern: -1) else { return }
        let count = randomSegSize / MemoryLayout<UInt32>.size
        shuffleOffsets(rs, count: count)
    }

    // MARK: - Prepare (open file, same as ObjC prepare)

    static func prepare(path: String, testSize: UInt64, isRead: Bool, fillRandom: Bool) -> Int32 {
        unlink(path)

        fillWired(random: fillRandom)

        var fst = fstore_t()
        fst.fst_flags = UInt32(F_ALLOCATECONTIG | F_ALLOCATEALL)
        fst.fst_posmode = F_PEOFPOSMODE
        fst.fst_offset = 0
        fst.fst_length = off_t(testSize)

        if isRead {
            let writeFd = open(path, O_CREAT | O_EXCL | O_RDWR, S_IRUSR | S_IWUSR)
            guard writeFd >= 0 else { return -1 }
            _ = fcntl(writeFd, F_PREALLOCATE, &fst)
            _ = fcntl(writeFd, F_NOCACHE, 1)

            if let w = wiredMemory, w != MAP_FAILED {
                let segments = Int(testSize / wiredSize)
                for s in 0..<segments {
                    pwrite(writeFd, w, Int(wiredSize), off_t(s) * off_t(wiredSize))
                }
            }
            close(writeFd)

            let readFd = open(path, O_RDONLY)
            guard readFd >= 0 else { return -1 }
            _ = fcntl(readFd, F_RDAHEAD, 0)
            _ = fcntl(readFd, F_NOCACHE, 1)
            return readFd
        } else {
            let fd = open(path, O_CREAT | O_EXCL | O_RDWR, S_IRUSR | S_IWUSR)
            guard fd >= 0 else { return -1 }
            _ = fcntl(fd, F_PREALLOCATE, &fst)
            _ = fcntl(fd, F_NOCACHE, 1)
            return fd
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

    static func test(fd: Int32, testSize: UInt64, blockSize: UInt64, qd: Int, isRead: Bool, isRandom: Bool, duration: Int, stopped: UnsafeMutablePointer<Bool>) -> (Float, Float) {
        guard let wired = wiredMemory, wired != MAP_FAILED else { return (0, 0) }

        let segments = Int(testSize / blockSize)
        let atomicCounter = swift_atomic_counter_create()
        defer { swift_atomic_counter_destroy(atomicCounter) }

        var timeBaseInfo = mach_timebase_info_data_t()
        mach_timebase_info(&timeBaseInfo)
        let timebase = Double(timeBaseInfo.numer) / Double(timeBaseInfo.denom)

        let timedOutPtr = UnsafeMutablePointer<Bool>.allocate(capacity: 1)
        timedOutPtr.initialize(to: false)
        defer { timedOutPtr.deallocate() }

        let threadErrorPtr = UnsafeMutablePointer<Int32>.allocate(capacity: 1)
        threadErrorPtr.initialize(to: 0)
        defer { threadErrorPtr.deallocate() }

        var timer: DispatchSourceTimer? = nil
        if duration > 0 {
            timer = DispatchSource.makeTimerSource(queue: .global())
            timer?.schedule(deadline: .now() + Double(duration))
            timer?.setEventHandler { timedOutPtr.pointee = true }
            timer?.resume()
        }

        let start = mach_absolute_time()

        var threads: [pthread_t?] = []
        var threadInfoPtrs: [UnsafeMutablePointer<DiskThreadInfo>] = []

        for _ in 0..<qd {
            let infoPtr = UnsafeMutablePointer<DiskThreadInfo>.allocate(capacity: 1)
            infoPtr.initialize(to: DiskThreadInfo(
                fd: fd, wired: wired, wiredSize: wiredSize,
                blockSize: blockSize, atomicCounter: atomicCounter,
                segments: segments, isRead: isRead,
                isRandom: isRandom, randomSegments: randomSegmentMemory,
                timedOut: timedOutPtr, stopped: stopped,
                threadError: threadErrorPtr
            ))
            threadInfoPtrs.append(infoPtr)
        }

        for infoPtr in threadInfoPtrs {
            var thread: pthread_t?
            pthread_create(&thread, nil, diskTestThread, infoPtr)
            threads.append(thread)
        }

        for thread in threads {
            if let t = thread { pthread_join(t, nil) }
        }

        for ptr in threadInfoPtrs { ptr.deallocate() }

        if !isRead {
            fsync(fd)
        }

        let end = mach_absolute_time()
        timer?.cancel()

        if threadErrorPtr.pointee != 0 {
            return (0, 0)
        }

        let elapsed = end - start
        let seconds = Double(elapsed) * timebase / 1_000_000_000.0
        guard seconds > 0 else { return (0, 0) }

        let actualSegCount = min(Int(swift_atomic_counter_get(atomicCounter)), segments)
        let testedSize = UInt64(actualSegCount) * blockSize
        let mbps = Float(Double(testedSize) / seconds / mbDivisor)
        let iops = Float(Double(actualSegCount) / seconds)

        return (mbps, iops)
    }

    // MARK: - Helpers

    private static func shuffleOffsets(_ offsets: UnsafeMutablePointer<UInt32>, count: Int) {
        for i in stride(from: count - 1, through: 1, by: -1) {
            let j = Int(arc4random_uniform(UInt32(i + 1)))
            let tmp = offsets[j]
            offsets[j] = offsets[i]
            offsets[i] = tmp
        }
    }
}

@_silgen_name("swift_atomic_counter_create")
func swift_atomic_counter_create() -> OpaquePointer

@_silgen_name("swift_atomic_counter_destroy")
func swift_atomic_counter_destroy(_ ptr: OpaquePointer)

@_silgen_name("swift_atomic_counter_increment")
func swift_atomic_counter_increment(_ ptr: OpaquePointer) -> Int

@_silgen_name("swift_atomic_counter_get")
func swift_atomic_counter_get(_ ptr: OpaquePointer) -> Int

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
    var timedOut: UnsafeMutablePointer<Bool>
    var stopped: UnsafeMutablePointer<Bool>
    var threadError: UnsafeMutablePointer<Int32>
}

private func diskTestThread(_ arg: UnsafeMutableRawPointer) -> UnsafeMutableRawPointer? {
    let infoPtr = arg.assumingMemoryBound(to: DiskThreadInfo.self)
    let info = infoPtr.pointee

    while !info.stopped.pointee && !info.timedOut.pointee {
        let s = Int(swift_atomic_counter_increment(info.atomicCounter))
        if s >= info.segments { break }

        var offset: UInt64 = UInt64(s)
        if info.isRandom, let rs = info.randomSegments {
            offset = UInt64(rs[s])
        }

        let fileOffset = off_t(offset * info.blockSize)
        var ss: ssize_t
        if info.isRead {
            ss = pread(info.fd, info.wired, Int(info.blockSize), fileOffset)
        } else {
            ss = pwrite(info.fd, info.wired, Int(info.blockSize), fileOffset)
        }

        if ss == -1 {
            info.threadError.pointee = Int32(errno)
            break
        }
    }
    return nil
}
