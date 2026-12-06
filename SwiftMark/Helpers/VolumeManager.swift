import Foundation
import AppKit
import DiskArbitration

struct VolumeInfo: Identifiable {
    let id = UUID()
    let mountPoint: String
    let volumeName: String
    let deviceModel: String
    let volumeType: String
    let isBootVolume: Bool
    let isReadOnly: Bool
    let size: UInt64
    let freeSize: UInt64
    let fstype: String
    let isLocal: Bool
}

@MainActor
class VolumeManager: ObservableObject {
    @Published var volumes: [VolumeInfo] = []
    @Published var selectedVolumeIndex: Int = 0

    private var daSession: DASession?
    nonisolated(unsafe) private var observers: [NSObjectProtocol] = []

    init() {
        daSession = DASessionCreate(kCFAllocatorDefault)
        refreshVolumes()

        let center = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.didMountNotification,
            NSWorkspace.didUnmountNotification,
            NSWorkspace.didRenameVolumeNotification,
        ]
        for name in names {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.refreshVolumes()
                }
            })
        }
    }

    deinit {
        let center = NSWorkspace.shared.notificationCenter
        for observer in observers {
            center.removeObserver(observer)
        }
    }

    var selectedVolume: VolumeInfo? {
        guard !volumes.isEmpty, selectedVolumeIndex < volumes.count else { return nil }
        return volumes[selectedVolumeIndex]
    }

    var selectedPath: String {
        guard let vol = selectedVolume else { return "/tmp" }
        return vol.isBootVolume ? "/tmp" : vol.mountPoint
    }

    func refreshVolumes() {
        let previousMountPoint = selectedVolume?.mountPoint
        volumes = Self.scanMountInfo(daSession: daSession)

        if let previousMountPoint,
           let index = volumes.firstIndex(where: { $0.mountPoint == previousMountPoint }) {
            selectedVolumeIndex = index
        } else if selectedVolumeIndex >= volumes.count {
            selectedVolumeIndex = volumes.isEmpty ? 0 : volumes.count - 1
        }
    }

    nonisolated static func testFilePath(for directory: String) -> String {
        let pid = ProcessInfo.processInfo.processIdentifier
        let r1 = arc4random()
        let r2 = arc4random()
        return "\(directory)/.us.katsura.swiftmark-\(pid)-\(String(r1, radix: 16, uppercase: true))\(String(r2, radix: 16, uppercase: true))"
    }

    private static func scanMountInfo(daSession: DASession?) -> [VolumeInfo] {
        var mounts: UnsafeMutablePointer<statfs>?
        let count = getmntinfo(&mounts, MNT_WAIT)
        guard count > 0, let mounts = mounts else { return [] }

        let fm = FileManager.default
        var result: [VolumeInfo] = []

        for i in 0..<Int(count) {
            var mount = mounts[i]
            let onname = withUnsafeBytes(of: &mount.f_mntonname) { buf in
                String(cString: buf.baseAddress!.assumingMemoryBound(to: CChar.self))
            }
            let fstype = withUnsafeBytes(of: &mount.f_fstypename) { buf in
                String(cString: buf.baseAddress!.assumingMemoryBound(to: CChar.self))
            }

            if ["devfs", "autofs", "nullfs"].contains(fstype) { continue }

            let isBootVolume = onname == "/"
            let isSnapshot = (mount.f_flags & UInt32(MNT_SNAPSHOT)) != 0
            if isSnapshot && !isBootVolume { continue }

            let dontBrowse = (mount.f_flags & UInt32(MNT_DONTBROWSE)) != 0
            let isNFS = fstype == "nfs"
            if dontBrowse && !isNFS && !isBootVolume { continue }

            let isLocal = (mount.f_flags & UInt32(MNT_LOCAL)) != 0
            let isReadOnly = (mount.f_flags & UInt32(MNT_RDONLY)) != 0

            var daVolumeName: String? = nil
            var daDeviceModel: String? = nil
            var daVolumeType: String? = nil

            if let daSession = daSession {
                let url = URL(fileURLWithPath: onname)
                if let disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, daSession, url as CFURL) {
                    if let desc = DADiskCopyDescription(disk) {
                        let dict = desc as! [String: Any]
                        daVolumeName = dict[kDADiskDescriptionVolumeNameKey as String] as? String
                        daDeviceModel = dict[kDADiskDescriptionDeviceModelKey as String] as? String
                        daVolumeType = dict["DAVolumeType"] as? String

                        let vendor = dict[kDADiskDescriptionDeviceVendorKey as String] as? String
                        if let vendor = vendor, let model = daDeviceModel {
                            daDeviceModel = "\(vendor) \(model)"
                        }
                        if daDeviceModel == nil {
                            daDeviceModel = localizedFSName(fstype: fstype, type: daVolumeType)
                        } else {
                            daDeviceModel = daDeviceModel?.trimmingCharacters(in: .whitespacesAndNewlines)
                        }
                        }
                }
            }

            if daDeviceModel == nil { daDeviceModel = "Unknown Device" }
            if daVolumeName == nil { daVolumeName = URL(fileURLWithPath: onname).lastPathComponent }
            if daVolumeType == nil { daVolumeType = "" }

            var size: UInt64 = 0
            var freeSize: UInt64 = 0
            do {
                let attrs = try fm.attributesOfFileSystem(forPath: onname)
                if let s = attrs[FileAttributeKey.systemSize] as? NSNumber { size = s.uint64Value }
                if let f = attrs[FileAttributeKey.systemFreeSize] as? NSNumber { freeSize = f.uint64Value }
            } catch {
                let bsize = UInt64(mount.f_bsize)
                size = mount.f_blocks * bsize
                freeSize = mount.f_bfree * bsize
            }

            result.append(VolumeInfo(
                mountPoint: onname,
                volumeName: daVolumeName ?? onname,
                deviceModel: daDeviceModel ?? "Unknown",
                volumeType: daVolumeType ?? "",
                isBootVolume: isBootVolume,
                isReadOnly: isReadOnly,
                size: size,
                freeSize: freeSize,
                fstype: fstype,
                isLocal: isLocal
            ))
        }
        return result
    }

    private static func localizedFSName(fstype: String, type: String?) -> String {
        switch fstype {
        case "apfs": return (type?.isEmpty ?? true) ? "Apple File System (APFS)" : type!
        case "hfs": return type ?? "Mac OS Extended: HFS+"
        case "msdos": return type ?? "MS-DOS (FAT)"
        case "exfat": return type ?? "Extended File Allocation Table: exFAT"
        case "ntfs": return "Windows NT File System (NTFS)"
        case "smbfs": return "Server Message Block: SMB"
        case "nfs": return "Network File System: NFS"
        default: return type ?? fstype
        }
    }
}
