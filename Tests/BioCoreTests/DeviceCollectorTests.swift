import CoreAudio
import Foundation
import Testing
@testable import BioCore

@Suite("Device inventory")
struct DeviceCollectorTests {
    private func disks(_ ids: [Int]) -> [StorageSpace] {
        ids.map { StorageSpace(id: "disk\($0)", name: "Backup", connection: "USB",
                               isStartup: false, total: 100, free: 30) }
    }

    @Test("Two drives per page, wrap in both directions and jump to any matching drive",
          arguments: [0, 1, 2, 3, 5, 10, 12, 37, 100])
    func testDrivePages(count: Int) {
        var pager = StoragePager()
        let mounted = disks(Array(0..<count))
        pager.update(mounted)
        #expect(pager.count == max(1, (count + 1) / 2))
        var displayed: [StorageSpace] = []
        for _ in 0..<pager.count {
            #expect(pager.visible.count <= 2)
            displayed.append(contentsOf: pager.visible)
            pager.move(forward: true)
        }
        #expect(displayed == mounted)
        #expect(pager.page == 0)
        pager.move(forward: false)
        #expect(pager.page == pager.count - 1)
        for (index, drive) in mounted.enumerated().reversed() {
            pager.show(id: drive.id)
            #expect(pager.page == index / 2)
            #expect(pager.visible.contains(drive))
        }
    }

    @Test("Insertion keeps a selected drive visible even when names match")
    func testDriveInsertion() {
        var pager = StoragePager()
        pager.update(disks([1, 2, 3, 4, 5]))
        pager.show(id: "disk4")
        pager.update(disks([0, 1, 2, 3, 4, 5]))
        #expect(Array(pager.visible) == disks([4, 5]))
        pager.update(disks([0, 1, 2, 3, 5]))
        #expect(Array(pager.visible) == disks([5]))
        pager.show(id: "disk4") // Stale item in an open menu.
        #expect(pager.page == 2)
        pager.update(disks([0, 1, 2, 3]))
        #expect(Array(pager.visible) == disks([2, 3]))
        pager.update([])
        #expect(pager.visible.isEmpty)
        #expect(pager.page == 0)
    }

    @Test("Paging manually clears a previous jump and keeps the new pair in view")
    func testDrivePageAfterJump() {
        var pager = StoragePager()
        pager.update(disks([0, 1, 2, 3, 4, 5]))
        pager.show(id: "disk1")
        pager.move(forward: true)
        pager.update(disks([2, 3, 4, 5]))
        #expect(Array(pager.visible) == disks([2, 3]))
    }

    @Test("Capacity labels fit both gauges and retain fractional terabytes")
    func testStorageLabels() {
        #expect(TelemetryFormatter.formatDriveCapacity(245_054_767_104) == "245 GB")
        #expect(TelemetryFormatter.formatDriveCapacity(999_995_129_856) == "1 TB")
        #expect(TelemetryFormatter.formatDriveCapacity(1_500_000_000_000) == "1.5 TB")
    }

    @Test("Shared APFS space is counted once and the startup volume wins even on an external drive")
    func testContainers() {
        func disk(_ id: String, _ name: String, boot: Bool = false) -> StorageSpace {
            StorageSpace(id: id, name: name, connection: "PCIe", isStartup: boot, total: 100, free: 70)
        }
        let boot = disk("disk5", "System", boot: true)
        let internalDrive = disk("disk3", "Internal")
        let mounted = [disk("disk5", "Data"), internalDrive, boot, disk("disk6", "Internal")]
        let result = DeviceCollector.grouped(mounted)
        #expect(result == [boot, internalDrive, mounted[3]])
        #expect(result.map(\.total).reduce(0, +) == 300)
        #expect(abs(boot.percentUsed - 30) < 0.01)
        #expect(DeviceCollector.grouped([]).isEmpty)
    }

    @Test("Physical buses survive filtering while mounted installers are hidden")
    func testTransports() {
        #expect(DeviceCollector.storageConnection(bus: "Virtual Interface", internalDevice: nil) == nil)
        #expect(DeviceCollector.storageConnection(bus: "Disk Image", internalDevice: false) == nil)
        #expect(DeviceCollector.storageConnection(bus: "USB", internalDevice: false) == "External · USB")
        #expect(DeviceCollector.storageConnection(bus: "PCI-Express", internalDevice: false) == "External · PCIe")
        #expect(DeviceCollector.storageConnection(bus: "Apple Fabric", internalDevice: true) == "Internal")
    }

    @Test("USB hubs, billboard functions and built-in peripherals are not separate accessories")
    func testUSB() {
        #expect(DeviceCollector.peripheralName("Hub", deviceClass: 9, builtIn: false) == nil)
        #expect(DeviceCollector.peripheralName("Dock", deviceClass: 17, builtIn: false) == nil)
        #expect(DeviceCollector.peripheralName("Camera", deviceClass: 14, builtIn: true) == nil)
        #expect(DeviceCollector.peripheralName("  Headset ", deviceClass: 1, builtIn: false) == "Headset")
        #expect(DeviceCollector.peripheralName(nil, deviceClass: nil, builtIn: false) == "USB Device")
    }

    @Test("Built-in speakers, wired headphones and their microphones have English labels")
    func testAudio() {
        #expect(AudioRoute.builtInName(terminal: kAudioStreamTerminalTypeSpeaker, isInput: false) == "Built-in Speakers")
        #expect(AudioRoute.builtInName(terminal: kAudioStreamTerminalTypeHeadphones, isInput: false) == "Headphones")
        #expect(AudioRoute.builtInName(terminal: kAudioStreamTerminalTypeHeadsetMicrophone, isInput: true) == "Headset Mic")
    }

    @Test("Live storage reports plausible capacity and a vanished mount cannot reuse old values")
    func testVolumes() throws {
        let root = try #require(DiskCollector.readVolumeCapacity(at: "/"))
        #expect(root.total > 0)
        #expect(root.available + root.used == root.total)
        #expect(DiskCollector.readVolumeCapacity(at: "/Volumes/\(UUID())") == nil)
        let storage = DeviceCollector.mountedStorage()
        #expect(Set(storage.map(\.id)).count == storage.count)
        #expect(storage.filter(\.isStartup).count <= 1)
        if let startup = storage.first(where: \.isStartup) {
            #expect(startup.total == root.total)
            #expect(storage.first == startup)
        }
    }
}
