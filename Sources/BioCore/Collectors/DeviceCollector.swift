import DiskArbitration
import Foundation
import IOKit

/// The Hardware tab groups APFS volumes by shared space and keeps other partitions separate.
public struct StorageSpace: Equatable, Sendable {
    package let id: String
    public let name: String
    public let connection: String
    public let isStartup: Bool
    public let total: UInt64
    public let free: UInt64

    public var percentUsed: Double {
        total == 0 ? 0 : (1 - Double(min(free, total)) / Double(total)) * 100
    }
}

public struct PeripheralSnapshot: Equatable, Sendable {
    public let usb: [String]
    public let audio: [AudioRoute]
}

/// Deliberately separate from the regular telemetry loop. No device discovery in the menu bar.
public enum DeviceCollector {
    public static func peripherals() -> PeripheralSnapshot {
        PeripheralSnapshot(usb: usbDevices(), audio: AudioRoute.readAll())
    }

    public static func mountedStorage() -> [StorageSpace] {
        guard let session = DASessionCreate(nil) else { return [] }
        let root = URL(fileURLWithPath: "/", isDirectory: true)
        let volumes = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: nil, options: .skipHiddenVolumes
        ) ?? []
        let candidates = [root] + volumes.filter { $0.path.hasPrefix("/Volumes/") }
        let spaces = candidates.compactMap { url -> StorageSpace? in
            guard let disk = DADiskCreateFromVolumePath(nil, session, url as CFURL),
                  let info = DADiskCopyDescription(disk) as? [String: Any],
                  info[kDADiskDescriptionVolumeNetworkKey as String] as? Bool != true,
                  let bsd = info[kDADiskDescriptionMediaBSDNameKey as String] as? String,
                  let bus = info[kDADiskDescriptionDeviceProtocolKey as String] as? String,
                  let connection = storageConnection(
                    bus: bus, internalDevice: info[kDADiskDescriptionDeviceInternalKey as String] as? Bool
                  ),
                  let capacity = DiskCollector.readVolumeCapacity(at: url.path)
            else { return nil }

            let kind = info[kDADiskDescriptionVolumeKindKey as String] as? String
            let media = kind == "apfs" ? (DADiskCopyWholeDisk(disk) ?? disk) : disk
            return StorageSpace(
                id: mediaID(media, fallback: bsd),
                name: info[kDADiskDescriptionVolumeNameKey as String] as? String ?? url.lastPathComponent,
                connection: connection, isStartup: url.path == "/",
                total: capacity.total, free: capacity.available
            )
        }
        return grouped(spaces)
    }

    // BSD names can be reused if a drive is unplugged while its menu is open.
    private static func mediaID(_ disk: DADisk, fallback: String) -> String {
        let service = DADiskCopyIOMedia(disk)
        if service != 0 {
            defer { IOObjectRelease(service) }
            var identifier: UInt64 = 0
            if IORegistryEntryGetRegistryEntryID(service, &identifier) == KERN_SUCCESS {
                return "io:\(identifier)"
            }
        }
        return DADiskGetBSDName(disk).map { String(cString: $0) } ?? fallback
    }

    static func grouped(_ spaces: [StorageSpace]) -> [StorageSpace] {
        var seen = Set<String>()
        return spaces.sorted { a, b in
            if a.isStartup != b.isStartup { return a.isStartup }
            return a.name == b.name ? a.id < b.id : a.name < b.name
        }.filter { seen.insert($0.id).inserted }
    }

    static func storageConnection(bus: String, internalDevice: Bool?) -> String? {
        switch bus {
        case "Virtual Interface", "Disk Image", "File": return nil
        case "Apple Fabric": return "Internal"
        default: break
        }
        let label = bus == "PCI-Express" ? "PCIe" : bus
        guard let internalDevice else { return label }
        return (internalDevice ? "Internal" : "External") + " · " + label
    }

    static func peripheralName(_ name: String?, deviceClass: Int?, builtIn: Bool) -> String? {
        // Hubs and USB Billboard descriptors describe the dock itself.
        guard !builtIn, deviceClass != 9, deviceClass != 17 else { return nil }
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "USB Device" : trimmed
    }

    private static func usbDevices() -> [String] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"),
                                           &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var names = [String]()
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            func property(_ key: String) -> Any? {
                IORegistryEntryCreateCFProperty(service, key as CFString, nil, 0)?.takeRetainedValue()
            }
            if let name = peripheralName(property("USB Product Name") as? String,
                                         deviceClass: property("bDeviceClass") as? Int,
                                         builtIn: property("Built-In") as? Bool ?? false) {
                names.append(name)
            }
        }
        return names.sorted()
    }
}
