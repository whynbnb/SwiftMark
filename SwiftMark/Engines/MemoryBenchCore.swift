import Darwin
import Foundation
import Synchronization

// Swift port of CMemmark/memmark_core.c.
//
// The memory-touching kernels (tbread/ntbread/tbzero/ntbzero and the x86
// variants) still live in CMemmark/memmark_read_write.c because they need
// inline assembly for the non-temporal hints. Everything else -- allocation,
// wiring, thread orchestration, timing, random offset table -- is Swift.

enum MemoryAccess {
    case read
    case write
}

enum MemorySequential {
    case sequential
    case random
}

enum MemoryValuePattern {
    case random
    case zero
}

enum MemoryKind: UInt32 {
    case memmove = 0
    case nonTemporal = 1
    case temporal = 2
#if arch(x86_64)
    case rep = 3
#endif
}

private typealias MemoryKernel = @convention(c) (
    UnsafeMutableRawPointer?, UnsafeRawPointer?, Int
) -> UnsafeMutableRawPointer?

struct MemorySample {
    var gbps: Float
    var seconds: Double
    var passes: Int
    var verified: Bool = true
}

// MM_MAX_THREADS * MM_MAX_BLOCK_SIZE from memmark_core.h
private let maxThreadCount = 64
private let maxBufferSize = maxThreadCount * 1024 * 1024

// MARK: - C kernels

@_silgen_name("memmove")
func kernelMemmove(
    _ dst: UnsafeMutableRawPointer?, _ src: UnsafeRawPointer?, _ len: Int
) -> UnsafeMutableRawPointer?

@_silgen_name("memzero")
func kernelMemzero(
    _ dst: UnsafeMutableRawPointer?, _ src: UnsafeRawPointer?, _ len: Int
) -> UnsafeMutableRawPointer?

@_silgen_name("memmark_timing_fence")
func memoryTimingFence()

@_silgen_name("memmark_chase")
func kernelChase(_ base: UnsafeRawPointer, _ hops: Int) -> UInt64

@_silgen_name("memmark_xor")
func kernelXor(_ src: UnsafeRawPointer, _ len: Int) -> UInt64

@_silgen_name("tbread")
func kernelTbread(
    _ dst: UnsafeMutableRawPointer?, _ src: UnsafeRawPointer?, _ len: Int
) -> UnsafeMutableRawPointer?

@_silgen_name("ntbread")
func kernelNtbread(
    _ dst: UnsafeMutableRawPointer?, _ src: UnsafeRawPointer?, _ len: Int
) -> UnsafeMutableRawPointer?

@_silgen_name("tbzero")
func kernelTbzero(
    _ dst: UnsafeMutableRawPointer?, _ src: UnsafeRawPointer?, _ len: Int
) -> UnsafeMutableRawPointer?

@_silgen_name("ntbzero")
func kernelNtbzero(
    _ dst: UnsafeMutableRawPointer?, _ src: UnsafeRawPointer?, _ len: Int
) -> UnsafeMutableRawPointer?

#if arch(arm64)
@_silgen_name("tbpattern")
func kernelTbpattern(
    _ dst: UnsafeMutableRawPointer?, _ src: UnsafeRawPointer?, _ len: Int
) -> UnsafeMutableRawPointer?

@_silgen_name("ntbpattern")
func kernelNtbpattern(
    _ dst: UnsafeMutableRawPointer?, _ src: UnsafeRawPointer?, _ len: Int
) -> UnsafeMutableRawPointer?
#endif

#if arch(x86_64)
@_silgen_name("tbread_avx2")
func kernelTbreadAvx2(
    _ dst: UnsafeMutableRawPointer?, _ src: UnsafeRawPointer?, _ len: Int
) -> UnsafeMutableRawPointer?

@_silgen_name("ntbread_avx2")
func kernelNtbreadAvx2(
    _ dst: UnsafeMutableRawPointer?, _ src: UnsafeRawPointer?, _ len: Int
) -> UnsafeMutableRawPointer?

@_silgen_name("tbzero_avx2")
func kernelTbzeroAvx2(
    _ dst: UnsafeMutableRawPointer?, _ src: UnsafeRawPointer?, _ len: Int
) -> UnsafeMutableRawPointer?

@_silgen_name("ntbzero_avx2")
func kernelNtbzeroAvx2(
    _ dst: UnsafeMutableRawPointer?, _ src: UnsafeRawPointer?, _ len: Int
) -> UnsafeMutableRawPointer?

@_silgen_name("ntbread_sse41")
func kernelNtbreadSse41(
    _ dst: UnsafeMutableRawPointer?, _ src: UnsafeRawPointer?, _ len: Int
) -> UnsafeMutableRawPointer?

@_silgen_name("ntbzero_sse41")
func kernelNtbzeroSse41(
    _ dst: UnsafeMutableRawPointer?, _ src: UnsafeRawPointer?, _ len: Int
) -> UnsafeMutableRawPointer?

@_silgen_name("rbread")
func kernelRbread(
    _ dst: UnsafeMutableRawPointer?, _ src: UnsafeRawPointer?, _ len: Int
) -> UnsafeMutableRawPointer?

@_silgen_name("rbzero")
func kernelRbzero(
    _ dst: UnsafeMutableRawPointer?, _ src: UnsafeRawPointer?, _ len: Int
) -> UnsafeMutableRawPointer?
#endif

// MARK: - Core

/// Owns the wired buffers and runs the memory benchmarks.
///
/// The benchmark engine calls these methods serially from one background
/// queue at a time, so the mutable state is not internally synchronized.
final class MemoryBenchCore: @unchecked Sendable {
    private struct Kernels {
        var temporalRead: MemoryKernel
        var temporalWrite: MemoryKernel
        var nonTemporalRead: MemoryKernel
        var nonTemporalWrite: MemoryKernel
    }

    private var wired: UnsafeMutableRawPointer?
    private var buf: UnsafeMutableRawPointer?
    private var randomOffsets: UnsafeMutablePointer<off_t>?
    private var randomOffsetSize = 0
    private var randomBytes: UnsafeMutableRawPointer?
    private var testSize = 0
    private var latencyNodeCount = 0

    private static let targetSampleSeconds = 0.12
    private static let minCalibrationBytes = 1024 * 1024 * 1024
    private static let maxPasses = 1_000_000

    private var calibratedPasses: [SampleKey: Int] = [:]
    private var verifiedReadKeys: Set<SampleKey> = []
    private var sourceChecksums: [Int: UInt64] = [:]

    private let kernels: Kernels
    private let timebase: Double
    private let euid: uid_t

    init() {
        euid = geteuid()

        var info = mach_timebase_info_data_t()
        if mach_timebase_info(&info) == KERN_SUCCESS {
            timebase = Double(info.numer) / Double(info.denom)
        } else {
            timebase = 1
        }

        kernels = Self.resolveKernels()
    }

    // MARK: Prepare / cleanup

    func prepare(_ size: Int) -> Int32 {
        latencyNodeCount = 0
        testSize = size
        verifiedReadKeys.removeAll()
        sourceChecksums.removeAll()

        let prot = PROT_READ | PROT_WRITE
        let flags = MAP_ANON | MAP_PRIVATE
        let tag = Int32(VM_MEMORY_APPLICATION_SPECIFIC_1) << 24

        let w = mmap(nil, size, prot, flags, tag, 0)
        guard let wired = w, wired != MAP_FAILED else {
            return errno
        }
        self.wired = wired

        let b = mmap(nil, maxBufferSize, prot, flags, tag, 0)
        guard let buffer = b, buffer != MAP_FAILED else {
            return errno
        }
        buf = buffer

        guard let bytes = valloc(size) else {
            return ENOMEM
        }
        randomBytes = bytes
        arc4random_buf(bytes, size)

        let limit = size / 4096
        randomOffsetSize = limit * MemoryLayout<off_t>.size
        let o = mmap(nil, randomOffsetSize, prot, flags, tag, 0)
        guard let rawOffsets = o, rawOffsets != MAP_FAILED else {
            return errno
        }
        let offsets = rawOffsets.assumingMemoryBound(to: off_t.self)
        randomOffsets = offsets

        var r = mlock(offsets, randomOffsetSize)
        if r != 0 {
            return r
        }

        for i in 0..<limit {
            offsets[i] = off_t(i * 4096)
        }
        // Durstenfeld's shuffle.
        if limit > 1 {
            for i in stride(from: limit - 1, to: 0, by: -1) {
                let j = Int(arc4random_uniform(UInt32(i + 1)))
                let tmp = offsets[j]
                offsets[j] = offsets[i]
                offsets[i] = tmp
            }
        }

        r = mlock(wired, size)
        if r != 0 {
            return r
        }

        r = mlock(buffer, maxBufferSize)
        if r != 0 {
            return r
        }

        return r
    }

    func cleanup() -> Int32 {
        var r: Int32 = 0

        if let bytes = randomBytes {
            free(bytes)
            randomBytes = nil
        }

        if let wired {
            r = munlock(wired, testSize)
            r = munmap(wired, testSize)
            self.wired = nil
        }

        if let buf {
            r = munlock(buf, maxBufferSize)
            r = munmap(buf, maxBufferSize)
            self.buf = nil
        }

        if let offsets = randomOffsets {
            r = munlock(offsets, randomOffsetSize)
            r = munmap(offsets, randomOffsetSize)
            randomOffsets = nil
            randomOffsetSize = 0
        }

        latencyNodeCount = 0
        return r
    }

    // MARK: Latency

    /// Builds a single-cycle pointer chain with one node per 64-byte line.
    func prepareLatency(_ size: Int, layout: LatencyLayout) -> Int32 {
        guard size >= 4096, size % 64 == 0 else {
            return EINVAL
        }
        _ = cleanup()
        testSize = size

        let prot = PROT_READ | PROT_WRITE
        let flags = MAP_ANON | MAP_PRIVATE
        let tag = Int32(VM_MEMORY_APPLICATION_SPECIFIC_1) << 24

        let w = mmap(nil, size, prot, flags, tag, 0)
        guard let wired = w, wired != MAP_FAILED else {
            return errno
        }
        self.wired = wired

        let r = mlock(wired, size)
        if r != 0 {
            return r
        }

        let count = size / 64
        latencyNodeCount = count
        for i in 0..<count {
            wired.advanced(by: i * 64).storeBytes(of: UInt64(i * 64), as: UInt64.self)
        }

        switch layout {
        case .random:
            // One uniformly random cycle over every node.
            makeRandomCycle(wired, start: 0, end: count)
        case .pageLocal:
            // One cycle per page, then link the pages in a random order. 255
            // of every 256 hops stay in the same 16 KiB page, so the chain
            // keeps that page's TLB entry hot, while the random page order
            // defeats the sequential prefetcher.
            let pageNodes = max(1, Int(getpagesize()) / 64)
            var start = 0
            while start < count {
                let end = min(start + pageNodes, count)
                makeRandomCycle(wired, start: start, end: end)
                start = end
            }

            let pageCount = (count + pageNodes - 1) / pageNodes
            if pageCount > 1 {
                var pageCycle = Array(0..<pageCount)
                for i in stride(from: pageCount - 1, through: 1, by: -1) {
                    let j = Int(arc4random_uniform(UInt32(i)))
                    pageCycle.swapAt(i, j)
                }
                for page in 0..<pageCount {
                    let pageStart = page * pageNodes
                    let pageEnd = min(pageStart + pageNodes, count)
                    let nextStart = pageCycle[page] * pageNodes
                    let startOffset = UInt64(pageStart * 64)
                    // The page cycle is entered at its first node, so redirect
                    // the node that points back to that first node. Redirecting
                    // the last node instead would leave the chain before the
                    // remaining nodes of the page are visited.
                    var pred = pageStart
                    while pred < pageEnd {
                        let value = wired.advanced(by: pred * 64)
                            .load(as: UInt64.self)
                        if value == startOffset {
                            break
                        }
                        pred += 1
                    }
                    wired.advanced(by: (pred < pageEnd ? pred : pageEnd - 1) * 64)
                        .storeBytes(of: UInt64(nextStart * 64), as: UInt64.self)
                }
            }
        }

        return 0
    }

    /// Sattolo's algorithm over `[start, end)`: a uniformly random single cycle
    /// through those nodes, so following the pointers visits every node once.
    private func makeRandomCycle(
        _ base: UnsafeMutableRawPointer,
        start: Int,
        end: Int
    ) {
        let n = end - start
        guard n > 1 else { return }
        for i in stride(from: n - 1, through: 1, by: -1) {
            let j = Int(arc4random_uniform(UInt32(i)))
            let pi = base.advanced(by: (start + i) * 64)
            let pj = base.advanced(by: (start + j) * 64)
            let vi = pi.load(as: UInt64.self)
            let vj = pj.load(as: UInt64.self)
            pi.storeBytes(of: vj, as: UInt64.self)
            pj.storeBytes(of: vi, as: UInt64.self)
        }
    }

    /// Returns the dependent-load latency in nanoseconds.
    func measureLatency(targetSeconds: Double = 0.1) -> Double {
        guard let wired, latencyNodeCount > 1 else {
            return 0
        }

        // Keep the single-threaded chase on a performance core; otherwise the
        // L2 target can be larger than the efficiency core's cache.
        _ = pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0)

        let probeHops = 1_000_000
        var start = mach_absolute_time()
        _ = kernelChase(wired, probeHops)
        var end = mach_absolute_time()
        var seconds = Double(end - start) * timebase / 1_000_000_000.0
        guard seconds > 0 else {
            return 0
        }

        let estimated = targetSeconds * Double(probeHops) / seconds
        let hops = min(1_000_000_000, max(probeHops, Int(estimated)))

        start = mach_absolute_time()
        _ = kernelChase(wired, hops)
        end = mach_absolute_time()
        seconds = Double(end - start) * timebase / 1_000_000_000.0
        guard seconds > 0 else {
            return 0
        }
        return seconds * 1_000_000_000.0 / Double(hops)
    }

    // MARK: Measurement

    private struct SampleKey: Hashable {
        var size: Int
        var blockSize: Int
        var threadCount: Int
        var kind: UInt32
        var isRead: Bool
        var isRandomAccess: Bool
        var isRandomValue: Bool
    }

    /// Runs a memory benchmark sample and returns GB/s.
    ///
    /// The first call for a configuration times one pass, then repeats the scan
    /// so the sample lasts about `targetSampleSeconds`. The probe doubles as a
    /// warm-up, and later calls reuse the calibrated pass count.
    func measure(
        sequential: MemorySequential,
        access: MemoryAccess,
        size: Int,
        threadCount: Int,
        blockSize: Int,
        kind: MemoryKind,
        pattern: MemoryValuePattern
    ) -> MemorySample {
        guard let wired, let buf, size > 0, blockSize > 0, threadCount > 0 else {
            return MemorySample(gbps: 0, seconds: 0, passes: 0)
        }

        let isRead = access == .read
        if isRead {
            let set: MemoryKernel = pattern == .random ? kernelMemmove : kernelMemzero
            _ = set(wired, randomBytes, size)
        } else if kind == .temporal || kind == .nonTemporal {
            // Only these write operations read from the scratch buffer. The
            // memmove (bzero) and rep (rbzero) writes always store zeros.
            if pattern == .random {
                arc4random_buf(buf, maxBufferSize)
            } else {
                _ = kernelMemzero(buf, nil, maxBufferSize)
            }
        }

        let key = SampleKey(
            size: size,
            blockSize: blockSize,
            threadCount: threadCount,
            kind: kind.rawValue,
            isRead: isRead,
            isRandomAccess: sequential == .random,
            isRandomValue: pattern == .random
        )

        if let passes = calibratedPasses[key] {
            return verifyReadIfNeeded(
                runSample(
                    sequential: sequential,
                    access: access,
                    size: size,
                    threadCount: threadCount,
                    blockSize: blockSize,
                    kind: kind,
                    passes: passes,
                    pattern: pattern
                ),
                key: key,
                access: access,
                size: size,
                pattern: pattern
            )
        }

        // A single small pass is only a few milliseconds and gives a noisy
        // estimate. Probe at least 512 MiB so the pass count is stable.
        let probePasses = max(1, Self.minCalibrationBytes / size)
        let probe = runSample(
            sequential: sequential,
            access: access,
            size: size,
            threadCount: threadCount,
            blockSize: blockSize,
            kind: kind,
            passes: probePasses,
            pattern: pattern
        )
        guard probe.seconds > 0 else {
            return probe
        }
        guard probe.verified else {
            return probe
        }

        let perPassSeconds = probe.seconds / Double(probePasses)
        let passes = max(
            1,
            min(Self.maxPasses, Int((Self.targetSampleSeconds / perPassSeconds).rounded()))
        )
        calibratedPasses[key] = passes

        if passes == probePasses {
            return verifyReadIfNeeded(
                probe,
                key: key,
                access: access,
                size: size,
                pattern: pattern
            )
        }

        return verifyReadIfNeeded(
            runSample(
                sequential: sequential,
                access: access,
                size: size,
                threadCount: threadCount,
                blockSize: blockSize,
                kind: kind,
                passes: passes,
                pattern: pattern
            ),
            key: key,
            access: access,
            size: size,
            pattern: pattern
        )
    }

    /// Verifies the first read sample for a configuration by XOR-folding the
    /// buffer and comparing it with the data the setup wrote. Read kernels
    /// should never modify the source, so a mismatch indicates a bug.
    private func verifyReadIfNeeded(
        _ sample: MemorySample,
        key: SampleKey,
        access: MemoryAccess,
        size: Int,
        pattern: MemoryValuePattern
    ) -> MemorySample {
        guard access == .read, sample.seconds > 0, sample.verified,
              !verifiedReadKeys.contains(key), let wired else {
            return sample
        }
        verifiedReadKeys.insert(key)
        var result = sample
        result.verified = verifyRead(wired: wired, size: size, pattern: pattern)
        return result
    }

    private func verifyRead(
        wired: UnsafeMutableRawPointer,
        size: Int,
        pattern: MemoryValuePattern
    ) -> Bool {
        let expected: UInt64
        switch pattern {
        case .zero:
            expected = 0
        case .random:
            if let cached = sourceChecksums[size] {
                expected = cached
            } else {
                guard let randomBytes else { return false }
                expected = kernelXor(randomBytes, size)
                sourceChecksums[size] = expected
            }
        }
        return kernelXor(wired, size) == expected
    }

    private func runSample(
        sequential: MemorySequential,
        access: MemoryAccess,
        size: Int,
        threadCount: Int,
        blockSize: Int,
        kind: MemoryKind,
        passes: Int,
        pattern: MemoryValuePattern
    ) -> MemorySample {
        guard let wired, let buf else {
            return MemorySample(gbps: 0, seconds: 0, passes: passes)
        }

        let isRead = access == .read
        let limit = size / blockSize
        // The block index wraps with a mask because the test and block sizes
        // are powers of two, so the access order is the single-pass order
        // repeated and no per-pass barrier is needed.
        let wrapMask = (limit & (limit - 1)) == 0 ? limit - 1 : 0
        let gate = UnsafeMutablePointer<Atomic<Bool>>.allocate(capacity: 1)
        gate.initialize(to: Atomic(false))
        let index = UnsafeMutablePointer<Atomic<Int>>.allocate(capacity: 1)
        index.initialize(to: Atomic(0))
        let doneCount = UnsafeMutablePointer<Int>.allocate(capacity: 1)
        doneCount.initialize(to: 0)
        let doneMutex = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)
        doneMutex.initialize(to: pthread_mutex_t())
        let doneCond = UnsafeMutablePointer<pthread_cond_t>.allocate(capacity: 1)
        doneCond.initialize(to: pthread_cond_t())
        pthread_mutex_init(doneMutex, nil)
        pthread_cond_init(doneCond, nil)
        defer {
            pthread_cond_destroy(doneCond)
            pthread_mutex_destroy(doneMutex)
            doneCond.deallocate()
            doneMutex.deallocate()
            doneCount.deallocate()
            index.deallocate()
            gate.deallocate()
        }

        let op = operation(kind: kind, isRead: isRead)
        let entry: @convention(c) (UnsafeMutableRawPointer) -> UnsafeMutableRawPointer?
        switch (sequential, access) {
        case (.sequential, .read): entry = sequentialReadWorker
        case (.sequential, .write): entry = sequentialWriteWorker
        case (.random, .read): entry = randomReadWorker
        case (.random, .write): entry = randomWriteWorker
        }

        let threads = UnsafeMutablePointer<pthread_t?>.allocate(capacity: threadCount)
        threads.initialize(repeating: nil, count: threadCount)
        let contexts = UnsafeMutablePointer<WorkerContext>.allocate(capacity: threadCount)
        defer {
            contexts.deinitialize(count: threadCount)
            contexts.deallocate()
            threads.deallocate()
        }

        for i in 0..<threadCount {
            contexts.advanced(by: i).initialize(to: WorkerContext(
                threadIndex: i,
                threadCount: threadCount,
                blockSize: blockSize,
                limit: limit,
                passes: passes,
                wrapMask: wrapMask,
                op: op,
                gate: gate,
                index: index,
                doneCount: doneCount,
                doneMutex: doneMutex,
                doneCond: doneCond,
                wired: wired,
                buf: buf,
                offsets: randomOffsets,
                euid: euid
            ))
        }

        // Spawn the workers first. They wait on the gate, so thread creation
        // is not part of the measured interval.
        var created = 0
        for i in 0..<threadCount {
            if pthread_create(threads.advanced(by: i), nil, entry, contexts.advanced(by: i)) == 0 {
                created += 1
            } else {
                break
            }
        }

        if created != threadCount {
            // Release the threads that exist and bail out.
            gate.pointee.store(true, ordering: .sequentiallyConsistent)
            for i in 0..<created {
                pthread_join(threads[i]!, nil)
            }
            return MemorySample(gbps: 0, seconds: 0, passes: passes)
        }

        memoryTimingFence()
        let start = mach_absolute_time()
        gate.pointee.store(true, ordering: .sequentiallyConsistent)

        pthread_mutex_lock(doneMutex)
        while doneCount.pointee < created {
            pthread_cond_wait(doneCond, doneMutex)
        }
        pthread_mutex_unlock(doneMutex)
        memoryTimingFence()
        let end = mach_absolute_time()

        for i in 0..<created {
            pthread_join(threads[i]!, nil)
        }

        let seconds = Double(end - start) * timebase / 1_000_000_000.0
        guard seconds > 0 else {
            return MemorySample(gbps: 0, seconds: 0, passes: passes)
        }

        var verified = true
        if !isRead, (kind == .temporal || kind == .nonTemporal) {
            let expected: UInt64
            switch pattern {
            case .zero:
                expected = 0
            case .random:
                #if arch(arm64)
                // arm64 writes broadcast the first 64-bit word of the pattern
                // buffer; the x86 kernels store zeros.
                expected = buf.load(fromByteOffset: 0, as: UInt64.self)
                #else
                expected = 0
                #endif
            }
            verified = verifyWrite(wired: wired, expected: expected, size: size)
        }

        return MemorySample(
            gbps: Float(Double(size * passes) / seconds / 1_000_000_000.0),
            seconds: seconds,
            passes: passes,
            verified: verified
        )
    }

    /// Spot-checks the first 8 bytes of every 4 KiB page against the pattern
    /// written by the temporal / non-temporal kernels. This runs after the
    /// timed interval.
    private func verifyWrite(
        wired: UnsafeMutableRawPointer,
        expected: UInt64,
        size: Int
    ) -> Bool {
        var offset = 0
        while offset + MemoryLayout<UInt64>.size <= size {
            if wired.load(fromByteOffset: offset, as: UInt64.self) != expected {
                return false
            }
            offset += 4096
        }
        return true
    }

    // MARK: Kernels

    private func operation(kind: MemoryKind, isRead: Bool) -> MemoryKernel {
        switch kind {
        case .memmove:
            return isRead ? kernelMemmove : kernelMemzero
        case .temporal:
            return isRead ? kernels.temporalRead : kernels.temporalWrite
        case .nonTemporal:
            return isRead ? kernels.nonTemporalRead : kernels.nonTemporalWrite
#if arch(x86_64)
        case .rep:
            return isRead ? kernelRbread : kernelRbzero
#endif
        }
    }

    private static func resolveKernels() -> Kernels {
#if arch(x86_64)
        // A Swift function can only be converted to a C function pointer when
        // it is referenced directly, so return a whole Kernels value for each
        // instruction-set level instead of assigning through variables.
        if sysctlInt32("hw.optional.avx2_0") != 0 {
            return Kernels(
                temporalRead: kernelTbreadAvx2,
                temporalWrite: kernelTbzeroAvx2,
                nonTemporalRead: kernelNtbreadAvx2,
                nonTemporalWrite: kernelNtbzeroAvx2
            )
        }
        if sysctlInt32("hw.optional.sse4_1") != 0 {
            return Kernels(
                temporalRead: kernelTbread,
                temporalWrite: kernelTbzero,
                nonTemporalRead: kernelNtbreadSse41,
                nonTemporalWrite: kernelNtbzeroSse41
            )
        }
        return Kernels(
            temporalRead: kernelTbread,
            temporalWrite: kernelTbzero,
            nonTemporalRead: kernelNtbread,
            nonTemporalWrite: kernelNtbzero
        )
#else
        return Kernels(
            temporalRead: kernelTbread,
            temporalWrite: kernelTbpattern,
            nonTemporalRead: kernelNtbread,
            nonTemporalWrite: kernelNtbpattern
        )
#endif
    }

#if arch(x86_64)
    private static func sysctlInt32(_ name: String) -> Int32 {
        var value: Int32 = 0
        var len = MemoryLayout<Int32>.size
        sysctlbyname(name, &value, &len, nil, 0)
        return value
    }
#endif
}

// MARK: - Workers

private struct WorkerContext {
    var threadIndex: Int
    var threadCount: Int
    var blockSize: Int
    var limit: Int
    var passes: Int
    var wrapMask: Int
    var op: MemoryKernel
    var gate: UnsafeMutablePointer<Atomic<Bool>>
    var index: UnsafeMutablePointer<Atomic<Int>>
    var doneCount: UnsafeMutablePointer<Int>
    var doneMutex: UnsafeMutablePointer<pthread_mutex_t>
    var doneCond: UnsafeMutablePointer<pthread_cond_t>
    var wired: UnsafeMutableRawPointer
    var buf: UnsafeMutableRawPointer
    var offsets: UnsafeMutablePointer<off_t>?
    var euid: uid_t
}

@inline(__always)
private func waitForStart(_ context: WorkerContext) {
    while !context.gate.pointee.load(ordering: .sequentiallyConsistent) {
        sched_yield()
    }
}

@inline(__always)
private func markDone(_ context: WorkerContext) {
    pthread_mutex_lock(context.doneMutex)
    context.doneCount.pointee += 1
    if context.doneCount.pointee == context.threadCount {
        pthread_cond_signal(context.doneCond)
    }
    pthread_mutex_unlock(context.doneMutex)
}

/// Splits the total `limit * passes` block accesses across the workers without
/// dropping blocks when the thread count does not divide the block count. The
/// shared atomic index then gives every block exactly `passes` accesses.
@inline(__always)
private func assignedWorkUnits(_ context: WorkerContext) -> Int {
    let total = context.limit * context.passes
    let base = total / context.threadCount
    let extra = total % context.threadCount
    return base + (context.threadIndex < extra ? 1 : 0)
}

private func configureThread(euid: uid_t) {
    if euid == 0 {
        var policy: Int32 = 0
        var param = sched_param()
        let tid = pthread_self()
        guard pthread_getschedparam(tid, &policy, &param) == 0 else {
            return
        }
        policy = SCHED_FIFO
        param.sched_priority = sched_get_priority_max(policy)
        _ = pthread_setschedparam(tid, policy, &param)
    } else {
        // Apple recommends QoS classes over pthread_setschedparam on Apple
        // silicon. A priority call would opt the thread out of the QoS system
        // and the scheduler could keep it on an efficiency core.
        _ = pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0)
    }
}

private func sequentialReadWorker(_ raw: UnsafeMutableRawPointer) -> UnsafeMutableRawPointer? {
    let context = raw.assumingMemoryBound(to: WorkerContext.self).pointee
    configureThread(euid: context.euid)
    waitForStart(context)

    let total = assignedWorkUnits(context)
    let dst = context.buf.advanced(by: context.blockSize * context.threadIndex)
    for _ in 0..<total {
        let raw = context.index.pointee.wrappingAdd(1, ordering: .sequentiallyConsistent).oldValue
        let bi = context.wrapMask != 0 ? (raw & context.wrapMask) : (raw % context.limit)
        _ = context.op(dst, context.wired.advanced(by: context.blockSize * bi), context.blockSize)
    }
    memoryTimingFence()
    markDone(context)
    return nil
}

private func sequentialWriteWorker(_ raw: UnsafeMutableRawPointer) -> UnsafeMutableRawPointer? {
    let context = raw.assumingMemoryBound(to: WorkerContext.self).pointee
    configureThread(euid: context.euid)
    waitForStart(context)

    let total = assignedWorkUnits(context)
    let src = context.buf
    for _ in 0..<total {
        let raw = context.index.pointee.wrappingAdd(1, ordering: .sequentiallyConsistent).oldValue
        let bi = context.wrapMask != 0 ? (raw & context.wrapMask) : (raw % context.limit)
        _ = context.op(context.wired.advanced(by: context.blockSize * bi), src, context.blockSize)
    }
    memoryTimingFence()
    markDone(context)
    return nil
}

private func randomReadWorker(_ raw: UnsafeMutableRawPointer) -> UnsafeMutableRawPointer? {
    let context = raw.assumingMemoryBound(to: WorkerContext.self).pointee
    configureThread(euid: context.euid)
    waitForStart(context)

    let total = assignedWorkUnits(context)
    let dst = context.buf.advanced(by: context.blockSize * context.threadIndex)
    if let offsets = context.offsets {
        for _ in 0..<total {
            let raw = context.index.pointee.wrappingAdd(1, ordering: .sequentiallyConsistent).oldValue
            let bi = context.wrapMask != 0 ? (raw & context.wrapMask) : (raw % context.limit)
            _ = context.op(dst, context.wired.advanced(by: Int(offsets[bi])), context.blockSize)
        }
    }
    memoryTimingFence()
    markDone(context)
    return nil
}

private func randomWriteWorker(_ raw: UnsafeMutableRawPointer) -> UnsafeMutableRawPointer? {
    let context = raw.assumingMemoryBound(to: WorkerContext.self).pointee
    configureThread(euid: context.euid)
    waitForStart(context)

    let total = assignedWorkUnits(context)
    let src = context.buf
    if let offsets = context.offsets {
        for _ in 0..<total {
            let raw = context.index.pointee.wrappingAdd(1, ordering: .sequentiallyConsistent).oldValue
            let bi = context.wrapMask != 0 ? (raw & context.wrapMask) : (raw % context.limit)
            _ = context.op(context.wired.advanced(by: Int(offsets[bi])), src, context.blockSize)
        }
    }
    memoryTimingFence()
    markDone(context)
    return nil
}
