import Foundation

struct SystemInfo {
    static var cpuBrandString: String {
        var size: size_t = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        let count = Int(size / MemoryLayout<CChar>.size)
        guard count > 0 else { return "" }
        var buf = [CChar](repeating: 0, count: count)
        sysctlbyname("machdep.cpu.brand_string", &buf, &size, nil, 0)
        return buf.withUnsafeBufferPointer { ptr in
            String(cString: ptr.baseAddress!)
        }
    }

    static var machineModel: String {
        var size: size_t = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        let count = Int(size / MemoryLayout<CChar>.size)
        guard count > 0 else { return "" }
        var buf = [CChar](repeating: 0, count: count)
        sysctlbyname("hw.model", &buf, &size, nil, 0)
        return buf.withUnsafeBufferPointer { ptr in
            String(cString: ptr.baseAddress!)
        }
    }

    static var memSize: UInt64 {
        var value: Int64 = 0
        var size = MemoryLayout<Int64>.size
        sysctlbyname("hw.memsize", &value, &size, nil, 0)
        return UInt64(value)
    }

    static var physicalCPU: Int32 {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        sysctlbyname("hw.physicalcpu", &value, &size, nil, 0)
        return value
    }

    static var logicalCPU: Int32 {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        sysctlbyname("hw.logicalcpu", &value, &size, nil, 0)
        return value
    }

    /// Number of performance cores on Apple silicon. Falls back to the
    /// physical CPU count where `hw.perflevel0` is not available.
    static var performanceCoreCount: Int {
        let perLevel = sysctlInt32("hw.perflevel0.logicalcpu")
        return perLevel > 0 ? Int(perLevel) : max(1, Int(physicalCPU))
    }

    static var l1DataCacheSize: Int {
        let perLevel = sysctlInt64("hw.perflevel0.l1dcachesize")
        return Int(perLevel > 0 ? perLevel : sysctlInt64("hw.l1dcachesize"))
    }

    static var l2CacheSize: Int {
        let perLevel = sysctlInt64("hw.perflevel0.l2cachesize")
        return Int(perLevel > 0 ? perLevel : sysctlInt64("hw.l2cachesize"))
    }

    private static func sysctlInt64(_ name: String) -> Int64 {
        var value: Int64 = 0
        var size = MemoryLayout<Int64>.size
        sysctlbyname(name, &value, &size, nil, 0)
        return value
    }

    private static func sysctlInt32(_ name: String) -> Int32 {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        sysctlbyname(name, &value, &size, nil, 0)
        return value
    }

    private static let cachedMemoryType: String = loadMemoryType()

    static var memoryInfoString: String {
        let memGiB = Double(memSize) / 1_073_741_824.0
        return "\(cachedMemoryType) \(String(format: "%.0f", memGiB))GB / \(cpuBrandString)"
    }

    static func diskInfoString(for volume: VolumeInfo, freeLabel: String = "Free") -> String {
        let sizeGiB = Double(volume.size) / 1_073_741_824.0
        let sizeStr = String(format: "%.0f", sizeGiB)
        let freeGiB = Double(volume.freeSize) / 1_073_741_824.0
        let freeStr = String(format: "%.0f", freeGiB)
        let prefix = volume.isLocal ? volume.deviceModel : "\(volume.deviceModel) (\(volume.fstype.uppercased()))"
        return "\(prefix) \(sizeStr)GB (\(freeLabel): \(freeStr)GB)"
    }

    private static func loadMemoryType() -> String {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        task.arguments = ["SPMemoryDataType"]

        let pipe = Pipe()
        task.standardOutput = pipe
        try? task.run()
        task.waitUntilExit()

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard let output = String(data: data, encoding: .utf8) else { return "" }

        var type = ""
        for line in output.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("Type:") {
                let t = trimmed.replacingOccurrences(of: "Type:", with: "").trimmingCharacters(in: .whitespaces)
                if !t.isEmpty && t != "Empty" { type = t }
            }
        }
        return type
    }
}
