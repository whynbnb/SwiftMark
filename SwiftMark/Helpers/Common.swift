import Foundation

enum TestKind: Int {
    case all = 0
    case seqQT = 1
    case seq = 2
    case rnd4kQT = 3
    case rnd4k = 4
}

enum UnitType: Int {
    case mbps = 0
    case iops = 1
}

enum MemOperationType: String, CaseIterable {
    case memmove
    case temporal
    case nonTemporal = "non-temporal"
    #if arch(x86_64)
    case rep
    #endif

    static var allCases: [MemOperationType] {
        #if arch(x86_64)
        return [.memmove, .temporal, .nonTemporal, .rep]
        #else
        return [.memmove, .temporal, .nonTemporal]
        #endif
    }
}

/// Pointer-chain layout for the latency test. A fully random chain crosses
/// page boundaries on nearly every hop, so the measured time includes TLB
/// misses. The page-local layout keeps each page's nodes in one cycle and then
/// jumps to the next page, keeping the current page's TLB entry hot.
enum LatencyLayout: String, CaseIterable, Identifiable {
    case random
    case pageLocal

    var id: String { rawValue }

    func title(_ loc: Localizer) -> String {
        switch self {
        case .random:
            return loc("Random")
        case .pageLocal:
            return loc("Page-local")
        }
    }
}

enum MemoryTarget: String, CaseIterable, Identifiable, Hashable {
    case main
    case l1
    case l2

    var id: String { rawValue }

    var bytes: Int? {
        switch self {
        case .main: return nil
        case .l1: return SystemInfo.l1DataCacheSize
        case .l2: return SystemInfo.l2CacheSize
        }
    }

    func title(_ loc: Localizer) -> String {
        switch self {
        case .main:
            return loc("Main Memory")
        case .l1:
            return "L1 (\(Self.sizeLabel(SystemInfo.l1DataCacheSize)))"
        case .l2:
            return "L2 (\(Self.sizeLabel(SystemInfo.l2CacheSize)))"
        }
    }

    /// Working set used by the pointer-chase latency test. The L2 target uses
    /// half the cache so the chain, TLB entries and the rest of the process do
    /// not evict each other.
    var latencyBytes: Int {
        switch self {
        case .l1: return SystemInfo.l1DataCacheSize
        case .l2: return max(64 * 1024, SystemInfo.l2CacheSize / 2)
        case .main: return 256 * 1024 * 1024
        }
    }

    /// Worker count used when the thread picker is set to Auto. Cache targets
    /// stay on the performance-core cluster whose caches were detected; main
    /// memory uses up to eight workers.
    var autoThreadCount: Int {
        switch self {
        case .main:
            return max(1, min(8, Int(SystemInfo.logicalCPU)))
        case .l1, .l2:
            return max(1, min(8, SystemInfo.performanceCoreCount))
        }
    }

    var sequentialBlockSize: Int? {
        guard let bytes else { return nil }
        return max(4096, bytes / 8)
    }

    var shortBlockLabel: String {
        guard let blockSize = sequentialBlockSize else { return "1M" }
        let kib = blockSize / 1024
        return kib >= 1024 ? "\(kib / 1024)M" : "\(kib)K"
    }

    private static func sizeLabel(_ bytes: Int) -> String {
        let kib = max(bytes, 0) / 1024
        if kib >= 1024 {
            return "\(kib / 1024) MiB"
        }
        return "\(kib) KiB"
    }
}
