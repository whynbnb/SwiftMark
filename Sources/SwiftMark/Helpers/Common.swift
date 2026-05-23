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
