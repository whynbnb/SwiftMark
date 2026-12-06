import Foundation

extension [Float] {
    var median: Float {
        let sorted = self.sorted()
        let c = sorted.count
        if c == 0 { return 0 }
        if c & 1 == 1 { return sorted[c / 2] }
        return (sorted[c / 2 - 1] + sorted[c / 2]) / 2.0
    }
}

extension [Double] {
    var median: Double {
        let sorted = self.sorted()
        let c = sorted.count
        if c == 0 { return 0 }
        if c & 1 == 1 { return sorted[c / 2] }
        return (sorted[c / 2 - 1] + sorted[c / 2]) / 2.0
    }
}

// These formatters are only used from the main thread (view rendering).
private enum Formatters {
    static let mbps: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.minimumIntegerDigits = 1
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        formatter.usesGroupingSeparator = true
        formatter.numberStyle = .decimal
        return formatter
    }()

    static let iops: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.minimumIntegerDigits = 1
        formatter.minimumFractionDigits = 1
        formatter.maximumFractionDigits = 1
        formatter.usesGroupingSeparator = true
        formatter.numberStyle = .decimal
        return formatter
    }()

    static let gbps: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        return formatter
    }()
}

func formatMBps(_ value: Float) -> String {
    let string = Formatters.mbps.string(from: NSNumber(value: value)) ?? "0.00"
    return "\(string) MB/s"
}

func formatIOPS(_ value: Float, blockSize: UInt64) -> String {
    let iopsStr = Formatters.iops.string(from: NSNumber(value: value)) ?? "0.0"
    return "\(iopsStr) IOPS @ \(humanReadableBlockSize(blockSize))"
}

func formatGBps(_ value: Float) -> String {
    let v = min(max(value, 0.0), 9999.99)
    let string = Formatters.gbps.string(from: NSNumber(value: v)) ?? "0.00"
    return "\(string) GB/s"
}

func humanReadableBlockSize(_ blocksize: UInt64) -> String {
    let kiB: UInt64 = 1024
    let miB: UInt64 = 1024 * 1024
    let giB: UInt64 = 1024 * 1024 * 1024
    let tiB: UInt64 = 1024 * 1024 * 1024 * 1024

    if blocksize < kiB { return "\(blocksize) B" }
    else if blocksize < miB { return "\(blocksize / kiB) KiB" }
    else if blocksize < giB { return "\(blocksize / miB) MiB" }
    else if blocksize < tiB { return "\(blocksize / giB) GiB" }
    else { return "\(blocksize / tiB) TiB" }
}
