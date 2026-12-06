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

enum MemoryTarget: String, CaseIterable, Identifiable {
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
