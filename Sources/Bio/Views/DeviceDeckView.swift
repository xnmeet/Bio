import AppKit
import BioCore

/// The disk gauges and peripheral rows share the lower dashboard, never a separate page.
/// Keep their snapshots out of the fast GPU/network redraw path.
final class DeviceDeckView: CPURenderedView {
    private let dials = [StorageDialView(x: 10), StorageDialView(x: 157)]
    private let storagePrev = TactilePillButton(frame: CGRect(x: 212, y: 2, width: 19, height: 18))
    private let storageMenu = TactilePillButton(frame: CGRect(x: 232, y: 2, width: 37, height: 18))
    private let storageNext = TactilePillButton(frame: CGRect(x: 270, y: 2, width: 19, height: 18))
    var hasDrivePages: Bool { storage.count > 1 }
    private let usbNext = TactilePillButton(frame: CGRect(x: 232, y: 5, width: 57, height: 20))
    private let audioNext = TactilePillButton(frame: CGRect(x: 236, y: 74, width: 53, height: 19))
    private var colors: HUDResolvedColors?
    private var section = InspectSection.overview
    private var active = false
    private var monitor: Task<Void, Never>?
    private var storage = StoragePager()
    private var checkedStorage = false
    private var devices: PeripheralSnapshot?
    private var usbIndex = 0
    private var audioIndex = 0
    private var alternatives: [AudioRoute] { devices?.audio.filter { !$0.isDefault } ?? [] }

    override init(frame: NSRect) {
        super.init(frame: frame)
        for dial in dials { addSubview(dial) }
        for (button, label) in [(storagePrev, "Previous drives"), (storageMenu, "Show all drives"),
                                (storageNext, "Next drives"), (usbNext, "Next USB device"),
                                (audioNext, "Next available audio route")] {
            button.setAccessibilityLabel(label)
            button.toolTip = label
            button.fontSize = 9.5
            button.useMonoFont = true
            button.isHidden = true
            addSubview(button)
        }
        storagePrev.title = "‹"
        storagePrev.fontSize = 14
        storagePrev.onClick = { [weak self] in
            guard let self else { return }
            storage.move(forward: false)
            updatePages()
        }
        storageMenu.onClick = { [weak self] in
            guard let self else { return }
            let menu = driveMenu()
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: storageMenu.bounds.maxY + 2), in: storageMenu)
        }
        storageNext.title = "›"
        storageNext.fontSize = 14
        storageNext.onClick = { [weak self] in
            self?.storage.move(forward: true)
            self?.updatePages()
        }
        usbNext.onClick = { [weak self] in self?.usbIndex += 1; self?.updatePages() }
        audioNext.onClick = { [weak self] in self?.audioIndex += 1; self?.updatePages() }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func update(section: InspectSection, colors: HUDResolvedColors) {
        let changed = self.section != section
        self.section = section
        isHidden = section != .overview && section != .device
        if self.colors?.styleSignature != colors.styleSignature {
            self.colors = colors
            for button in [storagePrev, storageMenu, storageNext, usbNext, audioNext] {
                button.colors = colors
                button.customTextColor = colors.primaryInk
            }
        }
        updatePages()
        if changed { restartMonitor() }
    }

    func setActive(_ active: Bool) {
        guard self.active != active else { return }
        self.active = active
        restartMonitor()
    }

    private func restartMonitor() {
        monitor?.cancel()
        monitor = nil
        if !active || section != .overview {
            for dial in dials { dial.stop() }
        }
        guard active, !isHidden else { return }
        let readStorage = section == .overview
        monitor = Task.detached(priority: .utility) { [weak self] in
            var firstReading = true
            while !Task.isCancelled, self != nil {
                if readStorage {
                    let value = autoreleasepool { DeviceCollector.mountedStorage() }
                    await self?.apply(drives: value, animate: !firstReading)
                    firstReading = false
                } else {
                    let value = autoreleasepool { DeviceCollector.peripherals() }
                    await self?.apply(devices: value)
                }
                do { try await Task.sleep(for: .seconds(readStorage ? 5 : 3)) } catch { return }
            }
        }
    }

    func loadPreview() {
        if section == .overview { apply(drives: DeviceCollector.mountedStorage()) }
        if section == .device { apply(devices: DeviceCollector.peripherals()) }
    }

    private func apply(drives: [StorageSpace], animate: Bool = false) {
        guard !Task.isCancelled, !animate || storage.drives != drives else { return }
        let hadPages = hasDrivePages
        storage.update(drives)
        checkedStorage = true
        if hasDrivePages != hadPages { (superview as? CPURenderedView)?.invalidateCanvas() }
        updatePages(animateCapacity: active && animate)
    }

    private func apply(devices: PeripheralSnapshot) {
        guard !Task.isCancelled, self.devices != devices else { return }
        self.devices = devices
        updatePages()
    }

    private func driveMenu() -> NSMenu {
        let menu = NSMenu(title: "Drives")
        for (index, drive) in storage.drives.enumerated() {
            let space = TelemetryFormatter.formatStorageBytes(drive.free, decimals: drive.free > 999_999_999_999 ? 1 : 0)
            let item = NSMenuItem(title: "\(drive.name)  ·  \(space) free",
                                  action: #selector(jumpToDrive(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = drive.id
            item.state = storage.visible.indices.contains(index) ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    @objc private func jumpToDrive(_ item: NSMenuItem) {
        guard let id = item.representedObject as? String else { return }
        storage.show(id: id)
        updatePages()
    }

    private func updatePages(animateCapacity: Bool = false) {
        let visible = storage.visible
        for (index, dial) in dials.enumerated() {
            if section == .overview, let colors, index < visible.count {
                dial.show(visible[visible.startIndex + index], colors: colors, animated: animateCapacity)
            } else {
                dial.stop()
                dial.isHidden = true
            }
        }
        for b in [storagePrev, storageMenu, storageNext] {
            b.isHidden = section != .overview || !hasDrivePages
        }
        storageMenu.title = "\(storage.page + 1)/\(storage.count)"
        storageMenu.toolTip = "Show all \(storage.drives.count) drives"
        storageMenu.setAccessibilityLabel("Show all drives, page \(storage.page + 1) of \(storage.count)")
        func sync(_ button: TactilePillButton, index: inout Int, count: Int) {
            index %= max(count, 1)
            button.isHidden = section != .device || count < 2
            button.title = "\(index + 1)/\(count) ›"
        }
        sync(usbNext, index: &usbIndex, count: devices?.usb.count ?? 0)
        sync(audioNext, index: &audioIndex, count: alternatives.count)
        invalidateCanvas()
    }

    override func render(in ctx: CGContext) {
        guard let c = colors else { return }
        if section == .overview {
            drawStorage(ctx, c)
        } else if section == .device {
            drawPeripherals(ctx, c)
        }
    }

    private func drawStorage(_ ctx: CGContext, _ c: HUDResolvedColors) {
        guard !storage.drives.isEmpty else {
            text(checkedStorage ? "No mounted drives" : "Checking storage…", 10, 41, c.secondaryInk)
            return
        }
        let visible = storage.visible
        if visible.count == 2 {
            ctx.setFillColor(c.divider.cgColor)
            ctx.fill(CGRect(x: 149.5, y: 30, width: 1, height: 35))
        }
        for (slot, drive) in visible.enumerated() {
            let x: CGFloat = slot == 0 ? 10 : 157
            let compact = visible.count == 2
            let width: CGFloat = compact ? 90 : 225
            let offset = x + 45
            let nameWidth = width - (drive.isStartup ? 32 : 0)
            let font = HUDFontCache.sans(size: 10.8, weight: .medium)
            HUDChartDrawer.drawText(drive.name, at: CGPoint(x: offset, y: 28), font: font,
                                    color: c.primaryInk, maxWidth: nameWidth)
            if drive.isStartup {
                let badgeX = offset + min(nameWidth, HUDChartDrawer.measureText(drive.name, font: font).width) + 4
                HUDChartDrawer.fillCapsule(ctx, rect: CGRect(x: badgeX, y: 29, width: 27, height: 11), color: c.softInk)
                HUDChartDrawer.drawText("BOOT", at: CGPoint(x: badgeX, y: 30),
                                        font: HUDFontCache.mono(size: 7.2, weight: .semibold),
                                        color: c.softInkInverse, maxWidth: 27, alignment: .center)
            }
            let free = TelemetryFormatter.formatStorageBytes(drive.free, decimals: drive.free >= 1_000_000_000_000 ? 1 : 0)
            let capacity = TelemetryFormatter.formatDriveCapacity(drive.total)
            let bus = compact ? String(drive.connection.prefix { $0 != " " }) : drive.connection
            let measurement = HUDFontCache.mono(size: 10.1, weight: .medium)
            let suffixX = HUDChartDrawer.measureText(free, font: measurement).width + 3
            HUDChartDrawer.drawText(free, at: CGPoint(x: offset, y: 41.5), font: measurement,
                                    color: c.primaryInk, maxWidth: width)
            if suffixX < width {
                HUDChartDrawer.drawText("free", at: CGPoint(x: offset + suffixX, y: 41.5),
                                        font: HUDFontCache.sans(size: 9.8), color: c.secondaryInk,
                                        maxWidth: width - suffixX)
            }
            HUDChartDrawer.drawText("\(bus) · \(capacity)", at: CGPoint(x: offset, y: 54.5),
                                    font: HUDFontCache.sans(size: 9, tabular: true),
                                    color: c.secondaryInk, maxWidth: width)
        }
    }

    private func drawPeripherals(_ ctx: CGContext, _ c: HUDResolvedColors) {
        guard let devices else {
            text("Checking devices…", 12, 41, c.secondaryInk)
            return
        }
        let connected = !devices.usb.isEmpty
        label("USB", symbol: "cable.connector", at: 15, active: connected, ctx, c)
        text(connected ? devices.usb[usbIndex] : "No devices", 80, 8, connected ? c.primaryInk : c.secondaryInk,
             size: 11.2, width: 142, emphasis: true)
        if devices.usb.count == 1 {
            HUDChartDrawer.fillCircle(ctx, center: CGPoint(x: 231, y: 15), radius: 2.2, color: c.signal)
            text("Connected", 235, 9, c.primaryInk, size: 9.7, width: 54, right: true)
        }
        HUDChartDrawer.drawDashedDivider(ctx, y: 29, minX: 11, maxX: 289, color: c.divider)
        let output = devices.audio.first { $0.isDefault && !$0.isInput }
        let input = devices.audio.first { $0.isDefault && $0.isInput }
        let other = alternatives
        drawRoute("Output", symbol: "speaker.wave.2", output, y: 42, ctx, c)
        drawRoute("Input", symbol: "mic", input, y: 63, ctx, c)
        drawRoute("Other", symbol: "waveform", other.isEmpty ? nil : other[audioIndex], y: 84, ctx, c)
    }

    private func label(_ title: String, symbol: String, at y: CGFloat, active: Bool,
                       _ ctx: CGContext, _ c: HUDResolvedColors) {
        let ink = active ? c.primaryInk : c.secondaryInk
        let config = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .semibold)
            .applying(.init(paletteColors: [ink]))
        if let icon = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(config) {
            let rect = CGRect(x: 19 - icon.size.width / 2, y: y - icon.size.height / 2,
                              width: icon.size.width, height: icon.size.height)
            icon.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        text(title, 33, y - 6, c.secondaryInk, size: 9.8)
    }

    private func drawRoute(_ title: String, symbol: String, _ route: AudioRoute?, y: CGFloat,
                           _ ctx: CGContext, _ c: HUDResolvedColors) {
        label(title, symbol: symbol, at: y, active: route?.isDefault == true, ctx, c)
        let missing = title == "Other" ? "No other devices" : "Not connected"
        let more = title == "Other" && !audioNext.isHidden
        text(route?.name ?? missing, 80, y - 7, route == nil ? c.secondaryInk : c.primaryInk,
             size: 11, width: more ? 96 : 116, emphasis: true)
        guard let route else { return }
        let rate = route.sampleRate > 0 ? String(format: "%g kHz", route.sampleRate / 1000) : ""
        let detail = !route.isDefault ? "\(route.transport) · \(route.isInput ? "In" : "Out")"
            : (route.transport == "Built-in" ? rate : [route.transport, rate].filter { !$0.isEmpty }.joined(separator: " · "))
        text(detail, more ? 176 : 197, y - 5.5, c.secondaryInk, size: 9.1, width: more ? 57 : 92, right: true)
    }

    private func text(_ value: String, _ x: CGFloat, _ y: CGFloat, _ color: NSColor,
                      size: CGFloat = 10.1, width: CGFloat? = nil, right: Bool = false,
                      emphasis: Bool = false) {
        let font = HUDFontCache.sans(size: size, weight: emphasis ? .medium : .regular, tabular: !emphasis)
        HUDChartDrawer.drawText(value, at: CGPoint(x: x, y: y), font: font, color: color, maxWidth: width,
                                alignment: right ? .right : .left)
    }
}
