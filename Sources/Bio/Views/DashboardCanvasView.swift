import AppKit
import BioCore

// MARK: - 1. Nothing OS CPU Hero Card (5×7 LED Dot-Matrix Readout + 16-Col Peak-Hold Spectrum)

final class NothingCPUHeroCardView: FirstClickControlView {
    private var frameData: TelemetryFrame = .empty
    private var mood: BearMoodState = .chill
    private var histPeaks: [Double] = []
    private var colors: HUDResolvedColors?
    private var lastSig: String = ""

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityIdentifier("cpuHeroCard")
        toolTip = "Show the last 60 seconds of CPU activity"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func update(frameData: TelemetryFrame, mood: BearMoodState, histPeaks: [Double], colors: HUDResolvedColors) {
        let s = frameData.snapshot
        let sig = "\(colors.styleSignature)|\(frameData.sampleCount)|\(Int(s.cpu.totalUsage.rounded()))|\(Int(s.cpu.userUsage.rounded()))|\(mood.rawValue)"
        self.frameData = frameData
        self.mood = mood
        self.histPeaks = histPeaks
        self.colors = colors
        if sig != lastSig {
            lastSig = sig
            invalidateCanvas()
        }
    }

    override func render(in ctx: CGContext) {
        guard let c = colors else { return }
        let bg = isPressed ? c.hoverFill : c.tileFill
        HUDChartDrawer.fillNothingTile(ctx, rect: bounds, radius: 18, colors: c, fillOverride: bg)

        let cpu = frameData.snapshot.cpu
        let padX: CGFloat = 11.0

        // Top Header: Nothing Red LED + "BIO · M6 // ACTIVE" + right-aligned "12C"
        let dotCol = (mood == .busy || mood == .overheated || frameData.sampleCount % 2 == 0) ? c.signal : c.signal.withAlphaComponent(0.45)
        HUDChartDrawer.fillCircle(ctx, center: CGPoint(x: padX + 3.0, y: 15.0), radius: 2.75, color: dotCol)

        let chip = cpu.modelName
            .replacingOccurrences(of: "Apple ", with: "")
            .trimmingCharacters(in: .whitespaces)
            .uppercased()
        let hdrFont = HUDFontCache.mono(size: 8.8, weight: .bold)
        HUDChartDrawer.drawText("BIO · \(chip) // \(mood.hardwareCode)", at: CGPoint(x: padX + 9.5, y: 10.0), font: hdrFont, color: c.secondaryInk, maxWidth: 124)

        let coreStr = "\(cpu.logicalCores)C"
        let coreW = HUDChartDrawer.measureText(coreStr, font: hdrFont).width
        HUDChartDrawer.drawText(coreStr, at: CGPoint(x: bounds.width - padX - coreW, y: 10.0), font: hdrFont, color: c.tertiaryInk)

        // Middle: Genuine 5×7 Circular LED Dot-Matrix CPU Percentage
        let pctInt = Int(min(100, max(0, cpu.totalUsage)).rounded())
        let dotText = pctInt >= 100 ? "100%" : String(format: "%02d%%", pctInt)
        let isThreeDigit = pctInt >= 100
        let step: CGFloat = isThreeDigit ? 4.2 : 5.15
        let dotR: CGFloat = isThreeDigit ? 1.65 : 2.02
        HUDChartDrawer.drawDotMatrixText(
            in: ctx,
            text: dotText,
            origin: CGPoint(x: padX, y: 27.5),
            dotRadius: dotR,
            step: step,
            onColor: c.primaryInk,
            percentColor: c.signal,
            offColor: c.dotOff
        )

        // Compact stacked User / Sys tabular micro-readouts to the right of dot-matrix numeral
        if !isThreeDigit {
            let metaFont = HUDFontCache.mono(size: 8.6, weight: .semibold)
            let uStr = String(format: "U %02.0f", min(99, cpu.userUsage))
            let sStr = String(format: "S %02.0f", min(99, cpu.systemUsage))
            HUDChartDrawer.drawText(uStr, at: CGPoint(x: bounds.width - padX - 36, y: 31.5), font: metaFont, color: c.secondaryInk, maxWidth: 36, alignment: .right)
            HUDChartDrawer.drawText(sStr, at: CGPoint(x: bounds.width - padX - 36, y: 45.5), font: metaFont, color: c.tertiaryInk, maxWidth: 36, alignment: .right)
        }

        // Bottom: 16-Column Peak-Hold Red-Dot Mini Spectrum
        HUDChartDrawer.drawPeakHoldDotBars(
            in: ctx,
            rect: CGRect(x: padX, y: 73.5, width: bounds.width - padX * 2, height: 29.5),
            values: frameData.cpuHistory,
            peaks: histPeaks,
            columns: 16,
            rows: 6,
            colors: c
        )
    }
}

// MARK: - 2. Middle Twin Complementary Cards (32-Dot Memory Ring + 12-Core Hi-Fi Equalizer)

final class NothingMemoryRingCardView: FirstClickControlView {
    private var memory: MemoryMetrics = .empty
    private var colors: HUDResolvedColors?
    private var lastSig: String = ""

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityIdentifier("memoryBentoCard")
        toolTip = "Show CPU history and memory usage"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func update(memory: MemoryMetrics, colors: HUDResolvedColors) {
        let sig = "\(colors.styleSignature)|\(Int(memory.usagePercent.rounded()))|\(memory.usedBytes / 25_000_000)|\(memory.appBytes / 50_000_000)"
        self.memory = memory
        self.colors = colors
        if sig != lastSig {
            lastSig = sig
            invalidateCanvas()
        }
    }

    override func render(in ctx: CGContext) {
        guard let c = colors else { return }
        let bg = isPressed ? c.hoverFill : c.tileFill
        HUDChartDrawer.fillNothingTile(ctx, rect: bounds, radius: 18, colors: c, fillOverride: bg)

        let total = max(1.0, Double(memory.totalBytes))
        let ringRect = CGRect(x: 8.0, y: (bounds.height - 54.0) * 0.5, width: 54.0, height: 54.0)
        HUDChartDrawer.drawDottedMemoryRing(
            in: ctx,
            rect: ringRect,
            appFrac: Double(memory.appBytes) / total,
            wiredFrac: Double(memory.wiredBytes) / total,
            compFrac: Double(memory.compressedBytes) / total,
            totalPercent: memory.usagePercent,
            colors: c
        )

        let rightX: CGFloat = 67.0
        let hdrFont = HUDFontCache.mono(size: 8.2, weight: .bold)
        HUDChartDrawer.drawText("MEMORY", at: CGPoint(x: rightX, y: 12.5), font: hdrFont, color: c.tertiaryInk)

        let usedVal = String(format: "%.1f", Double(memory.usedBytes) / 1_073_741_824.0)
        let totVal = String(format: "/%.0fG", Double(memory.totalBytes) / 1_073_741_824.0)
        let bigFont = HUDFontCache.mono(size: 13.0, weight: .bold)
        let smallFont = HUDFontCache.mono(size: 8.5, weight: .medium)
        let usedW = HUDChartDrawer.measureText(usedVal, font: bigFont).width
        HUDChartDrawer.drawText(usedVal, at: CGPoint(x: rightX, y: 26.5), font: bigFont, color: c.primaryInk)
        HUDChartDrawer.drawText(totVal, at: CGPoint(x: rightX + usedW + 1.0, y: 30.2), font: smallFont, color: c.tertiaryInk)

        let freeG = String(format: "%.1fG free", Double(memory.freeBytes) / 1_073_741_824.0)
        HUDChartDrawer.drawText(freeG, at: CGPoint(x: rightX, y: 47.0), font: HUDFontCache.rounded(size: 9.2, weight: .medium, tabular: true), color: c.secondaryInk)
    }
}

final class NothingCoresEqualizerCardView: FirstClickControlView {
    private var cpu: CPUMetrics = .empty
    private var corePeaks: [Double] = []
    private var colors: HUDResolvedColors?
    private var lastSig: String = ""

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityIdentifier("coresBentoCard")
        toolTip = "Show top processes"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func update(cpu: CPUMetrics, corePeaks: [Double], colors: HUDResolvedColors) {
        let coreBucket = cpu.perCoreUsage.prefix(12).map { Int(($0 / 6.0).rounded()) }.reduce(0) { ($0 &* 31) &+ $1 }
        let peakBucket = corePeaks.prefix(12).map { Int(($0 / 6.0).rounded()) }.reduce(0) { ($0 &* 31) &+ $1 }
        let sig = "\(colors.styleSignature)|\(cpu.logicalCores)|\(coreBucket)|\(peakBucket)"
        self.cpu = cpu
        self.corePeaks = corePeaks
        self.colors = colors
        if sig != lastSig {
            lastSig = sig
            invalidateCanvas()
        }
    }

    override func render(in ctx: CGContext) {
        guard let c = colors else { return }
        let bg = isPressed ? c.hoverFill : c.tileFill
        HUDChartDrawer.fillNothingTile(ctx, rect: bounds, radius: 18, colors: c, fillOverride: bg)

        let padX: CGFloat = 9.5
        let hdrFont = HUDFontCache.mono(size: 8.2, weight: .bold)
        HUDChartDrawer.drawText("CORES EQ", at: CGPoint(x: padX, y: 8.5), font: hdrFont, color: c.tertiaryInk)

        let pkText = "PEAK"
        let pkW = HUDChartDrawer.measureText(pkText, font: hdrFont).width
        HUDChartDrawer.drawText(pkText, at: CGPoint(x: bounds.width - padX - pkW - 7.5, y: 8.5), font: hdrFont, color: c.signal)
        HUDChartDrawer.fillCircle(ctx, center: CGPoint(x: bounds.width - padX - 2.5, y: 13.5), radius: 2.2, color: c.signal)

        let series = normalizedCores(from: cpu)
        HUDChartDrawer.draw12CoreEqualizer(
            in: ctx,
            rect: CGRect(x: padX, y: 21.5, width: bounds.width - padX * 2, height: 44.5),
            values: series.values,
            peaks: corePeaks.isEmpty ? series.values : corePeaks,
            labels: series.labels,
            colors: c
        )
    }

    private func normalizedCores(from cpu: CPUMetrics) -> (values: [Double], labels: [String]) {
        let cores = cpu.perCoreUsage
        guard !cores.isEmpty else {
            return ([18, 14, 22, 18, 14, 12, 26, 16, 12, 10, 8, 8], ["S", "S", "P", "P", "P", "P", "E", "E", "E", "E", "E", "E"])
        }
        if cores.count <= 12 {
            var lbls: [String] = []
            for i in 0 ..< cores.count {
                if let cl = cpu.clusters.first(where: { $0.range.contains(i) }) {
                    lbls.append(cl.shortLabel)
                } else {
                    lbls.append("C")
                }
            }
            return (cores, lbls)
        }
        // Bucket >12 cores evenly into 12 equalizer bands
        let bands = 12
        let chunk = max(1, cores.count / bands)
        var vals: [Double] = []
        var lbls: [String] = []
        for i in 0 ..< bands {
            let start = i * chunk
            let end = (i == bands - 1) ? cores.count : min(cores.count, start + chunk)
            let sl = cores[start ..< end]
            vals.append(sl.isEmpty ? 0 : sl.reduce(0, +) / Double(sl.count))
            if let cl = cpu.clusters.first(where: { $0.range.contains(start) }) {
                lbls.append(cl.shortLabel)
            } else {
                lbls.append("C")
            }
        }
        return (vals, lbls)
    }
}

// MARK: - 3. Nothing 3-Mode Telemetry Deck (Embedded Pill Bar + IO LED / Top 4 / Interactive 60s Scrub Wave)

final class NothingDetailDeckView: CPURenderedView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    var onSectionSelected: ((InspectSection) -> Void)?
    var onOpenActivityMonitor: (() -> Void)?

    let tabBar = SlidingTabBarView(frame: CGRect(x: 10, y: 9, width: 280, height: 25))
    let cpuSortButton = TactilePillButton()
    let ramSortButton = TactilePillButton()
    let ipCopyButton = FirstClickControlView()

    private var section: InspectSection = .overview
    private var frameData: TelemetryFrame = .empty
    private var colors: HUDResolvedColors?

    private var sortByMemory: Bool = false
    private var copiedIP: Bool = false
    private var copiedPID: Int32?
    private var scrubColumn: Int? = nil
    private var trackingArea: NSTrackingArea?
    private var lastDetailSig: String = ""

    private let waveRect = CGRect(x: 10, y: 58, width: 280, height: 55)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)

        tabBar.onSelect = { [weak self] sec in
            self?.section = sec
            self?.scrubColumn = nil
            self?.syncControls()
            self?.lastDetailSig = ""
            self?.invalidateCanvas()
            self?.onSectionSelected?(sec)
        }

        cpuSortButton.title = "CPU"
        cpuSortButton.fontSize = 8.6
        cpuSortButton.useMonoFont = true
        cpuSortButton.isCapsule = true
        cpuSortButton.setAccessibilityIdentifier("procSortCPU")
        cpuSortButton.onClick = { [weak self] in
            self?.sortByMemory = false
            self?.syncControls()
            self?.lastDetailSig = ""
            self?.invalidateCanvas()
        }

        ramSortButton.title = "RAM"
        ramSortButton.fontSize = 8.6
        ramSortButton.useMonoFont = true
        ramSortButton.isCapsule = true
        ramSortButton.setAccessibilityIdentifier("procSortRAM")
        ramSortButton.onClick = { [weak self] in
            self?.sortByMemory = true
            self?.syncControls()
            self?.lastDetailSig = ""
            self?.invalidateCanvas()
        }

        ipCopyButton.setAccessibilityIdentifier("copyIPButton")
        ipCopyButton.toolTip = "Copy IP address"
        ipCopyButton.onClick = { [weak self] in
            guard let self else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(self.frameData.snapshot.network.ipAddress, forType: .string)
            self.copiedIP = true
            self.lastDetailSig = ""
            self.invalidateCanvas()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
                self?.copiedIP = false
                self?.lastDetailSig = ""
                self?.invalidateCanvas()
            }
        }

        addSubview(tabBar)
        addSubview(cpuSortButton)
        addSubview(ramSortButton)
        addSubview(ipCopyButton)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override func layout() {
        super.layout()
        tabBar.frame = CGRect(x: 10, y: 9, width: bounds.width - 20, height: 25)
        cpuSortButton.frame = CGRect(x: bounds.width - 78, y: 39.5, width: 32, height: 16.5)
        ramSortButton.frame = CGRect(x: bounds.width - 44, y: 39.5, width: 33, height: 16.5)
        ipCopyButton.frame = CGRect(x: 10, y: 92, width: 132, height: 22)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea { removeTrackingArea(existing) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        guard section == .details else { return }
        let pt = convert(event.locationInWindow, from: nil)
        if waveRect.contains(pt) {
            let rel = (pt.x - waveRect.minX) / max(1, waveRect.width)
            let col = min(23, max(0, Int((rel * 24.0).rounded(.down))))
            if scrubColumn != col {
                scrubColumn = col
                lastDetailSig = ""
                invalidateCanvas()
            }
        } else if scrubColumn != nil {
            scrubColumn = nil
            lastDetailSig = ""
            invalidateCanvas()
        }
    }

    override func mouseExited(with event: NSEvent) {
        if scrubColumn != nil {
            scrubColumn = nil
            lastDetailSig = ""
            invalidateCanvas()
        }
    }

    func update(section: InspectSection, frameData: TelemetryFrame, colors: HUDResolvedColors) {
        let sig: String
        switch section {
        case .overview:
            let s = frameData.snapshot
            sig = "ov|\(colors.styleSignature)|\(frameData.sampleCount % 2)|\(Int(s.gpu.deviceUtilization))|\(s.gpu.inUseMemoryBytes / 10_000_000)|\(Int(s.disk.usagePercent))|\(s.disk.availableBytes / 100_000_000)|\(s.network.ipAddress)|\(Int(s.network.downloadBytesPerSec / 512))|\(Int(s.network.uploadBytesPerSec / 512))|\(copiedIP)"
        case .processes:
            let list = sortByMemory ? frameData.processes.topByMemory.prefix(4) : frameData.processes.topByCPU.prefix(4)
            let procSig = list.map { "\($0.pid):\(Int($0.cpuPercent * 10)):\($0.memoryBytes / 1_048_576)" }.joined(separator: ",")
            sig = "pr|\(colors.styleSignature)|\(sortByMemory)|\(copiedPID ?? -1)|\(procSig)"
        case .details:
            let s = frameData.snapshot
            sig = "dt|\(colors.styleSignature)|\(frameData.sampleCount)|\(scrubColumn ?? -1)|\(Int(s.cpu.loadAverage.oneMinute * 100))|\(s.memory.usedBytes / 10_000_000)"
        }

        let styleChanged = (self.colors?.styleSignature != colors.styleSignature) || (self.section != section)
        self.section = section
        self.frameData = frameData
        self.colors = colors

        if styleChanged || tabBar.selectedSection != section {
            tabBar.selectedSection = section
            tabBar.colors = colors
        }
        syncControls()

        if sig != lastDetailSig {
            lastDetailSig = sig
            invalidateCanvas()
        }
    }

    private func syncControls() {
        guard let c = colors else { return }
        let isProcs = (section == .processes)
        cpuSortButton.isHidden = !isProcs
        ramSortButton.isHidden = !isProcs
        ipCopyButton.isHidden = (section != .overview)

        cpuSortButton.colors = c
        cpuSortButton.accentTint = c.signal
        cpuSortButton.isSelected = !sortByMemory
        cpuSortButton.customFill = !sortByMemory ? c.softInk : .clear

        ramSortButton.colors = c
        ramSortButton.accentTint = c.signal
        ramSortButton.isSelected = sortByMemory
        ramSortButton.customFill = sortByMemory ? c.softInk : .clear
    }

    // Right-click context menu on Processes tab
    override func menu(for event: NSEvent) -> NSMenu? {
        guard section == .processes else { return nil }
        let pt = convert(event.locationInWindow, from: nil)
        let items = topProcesses()
        let startY: CGFloat = 58
        let rowH: CGFloat = 18.5
        let idx = Int((pt.y - startY) / rowH)
        guard idx >= 0 && idx < items.count else { return nil }
        let proc = items[idx]

        let menu = NSMenu()
        let copyItem = NSMenuItem(title: "Copy PID (\(proc.pid))", action: #selector(handleCopyPID(_:)), keyEquivalent: "")
        copyItem.target = self
        copyItem.representedObject = proc.pid
        menu.addItem(copyItem)

        if !proc.executablePath.isEmpty {
            let revealItem = NSMenuItem(title: "Show in Finder", action: #selector(handleRevealProcess(_:)), keyEquivalent: "")
            revealItem.target = self
            revealItem.representedObject = proc.executablePath
            menu.addItem(revealItem)
        }

        let actItem = NSMenuItem(title: "Open Activity Monitor", action: #selector(handleOpenActivityMonitor), keyEquivalent: "")
        actItem.target = self
        menu.addItem(actItem)
        return menu
    }

    @objc private func handleCopyPID(_ sender: NSMenuItem) {
        guard let pid = sender.representedObject as? Int32 else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("\(pid)", forType: .string)
        copiedPID = pid
        lastDetailSig = ""
        invalidateCanvas()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            if self?.copiedPID == pid {
                self?.copiedPID = nil
                self?.lastDetailSig = ""
                self?.invalidateCanvas()
            }
        }
    }

    @objc private func handleRevealProcess(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    @objc private func handleOpenActivityMonitor() {
        onOpenActivityMonitor?()
    }

    private func topProcesses() -> [ProcessInfoItem] {
        let src = sortByMemory ? frameData.processes.topByMemory : frameData.processes.topByCPU
        return Array(src.prefix(4))
    }

    override func render(in ctx: CGContext) {
        guard let c = colors else { return }
        HUDChartDrawer.fillNothingTile(ctx, rect: bounds, radius: 18, colors: c)

        switch section {
        case .overview:
            renderIOHardware(ctx: ctx, c: c)
        case .processes:
            renderTopProcesses(ctx: ctx, c: c)
        case .details:
            renderWaveformScrub(ctx: ctx, c: c)
        }
    }

    // MARK: Tab 1 — Hardware (GPU LED Bar + SSD Dotted Bar + Dual-LED Network Console)

    private func renderIOHardware(ctx: CGContext, c: HUDResolvedColors) {
        let snap = frameData.snapshot
        let padX: CGFloat = 11.0
        let lblFont = HUDFontCache.mono(size: 9.8, weight: .bold)
        let valFont = HUDFontCache.mono(size: 10.0, weight: .bold)
        let subFont = HUDFontCache.mono(size: 8.8, weight: .medium)

        // Row 1: GPU Segmented LED Bar
        HUDChartDrawer.drawText("GPU", at: CGPoint(x: padX, y: 43.0), font: lblFont, color: c.primaryInk)
        HUDChartDrawer.drawSegmentedLEDBar(
            in: ctx,
            rect: CGRect(x: padX + 31, y: 46.5, width: 180, height: 5.5),
            fraction: snap.gpu.deviceUtilization / 100.0,
            segments: 14,
            highlightHotTail: true,
            activeColor: c.primaryInk,
            colors: c
        )
        let gpuPctStr = TelemetryFormatter.formatPercent(snap.gpu.deviceUtilization)
        HUDChartDrawer.drawText(
            gpuPctStr,
            at: CGPoint(x: bounds.width - padX - 42, y: 42.5),
            font: valFont,
            color: snap.gpu.deviceUtilization >= 78 ? c.signal : c.primaryInk,
            maxWidth: 42,
            alignment: .right
        )

        // Row 2: SSD Segmented Dotted Track
        HUDChartDrawer.drawText("SSD", at: CGPoint(x: padX, y: 64.5), font: lblFont, color: c.primaryInk)
        HUDChartDrawer.drawSegmentedLEDBar(
            in: ctx,
            rect: CGRect(x: padX + 31, y: 68.0, width: 180, height: 5.5),
            fraction: snap.disk.usagePercent / 100.0,
            segments: 14,
            highlightHotTail: true,
            activeColor: c.dotMid,
            colors: c
        )
        let ssdFree = TelemetryFormatter.formatStorageBytes(snap.disk.availableBytes, decimals: 0)
            .replacingOccurrences(of: " GB", with: "G")
        HUDChartDrawer.drawText(
            "\(ssdFree) free",
            at: CGPoint(x: bounds.width - padX - 61, y: 64.5),
            font: HUDFontCache.mono(size: 9.2, weight: .semibold),
            color: c.secondaryInk,
            maxWidth: 61,
            alignment: .right
        )

        // Architectural Dashed Divider
        HUDChartDrawer.drawDashedDivider(ctx, y: 86.5, minX: padX, maxX: bounds.width - padX, color: c.divider)

        // Row 3: Dual-LED Hardware Network Console
        let iface = snap.network.primaryInterface.uppercased()
        let ifaceW = HUDChartDrawer.measureText(iface, font: lblFont).width
        HUDChartDrawer.drawText(iface, at: CGPoint(x: padX, y: 94.5), font: lblFont, color: c.primaryInk)

        let ipStr = copiedIP ? "✓ COPIED" : snap.network.ipAddress
        HUDChartDrawer.drawText(
            ipStr,
            at: CGPoint(x: padX + ifaceW + 6, y: 95.0),
            font: subFont,
            color: copiedIP ? c.signal : c.secondaryInk,
            maxWidth: 102
        )

        // Hardware TX/RX Blinking LEDs + Compact Speeds
        let upStr = "↑\(TelemetryFormatter.formatCompactSpeed(snap.network.uploadBytesPerSec))"
        let downStr = "↓\(TelemetryFormatter.formatCompactSpeed(snap.network.downloadBytesPerSec))"
        let upW = HUDChartDrawer.measureText(upStr, font: HUDFontCache.mono(size: 9.5, weight: .semibold)).width
        let downW = HUDChartDrawer.measureText(downStr, font: valFont).width

        let upX = bounds.width - padX - upW
        let txActive = snap.network.uploadBytesPerSec > 1024 && (frameData.sampleCount % 2 == 0)
        HUDChartDrawer.fillCircle(ctx, center: CGPoint(x: upX - 5.5, y: 100.5), radius: 2.3, color: txActive ? c.signal : c.signal.withAlphaComponent(0.35))
        HUDChartDrawer.drawText(upStr, at: CGPoint(x: upX, y: 94.8), font: HUDFontCache.mono(size: 9.5, weight: .semibold), color: c.secondaryInk)

        let downX = upX - 15.0 - downW
        let rxActive = snap.network.downloadBytesPerSec > 1024
        HUDChartDrawer.fillCircle(ctx, center: CGPoint(x: downX - 5.5, y: 100.5), radius: 2.3, color: rxActive ? c.primaryInk : c.dotMid)
        HUDChartDrawer.drawText(downStr, at: CGPoint(x: downX, y: 94.2), font: valFont, color: c.primaryInk)

        // Micro VRAM + Uptime Telemetry Footnote
        let vram = TelemetryFormatter.formatMemoryBytes(snap.gpu.inUseMemoryBytes, decimals: 1)
        let up = TelemetryFormatter.formatUptime(snap.power.uptimeSeconds)
        HUDChartDrawer.drawText("VRAM \(vram)", at: CGPoint(x: padX, y: 115.5), font: HUDFontCache.mono(size: 8.4, weight: .medium), color: c.tertiaryInk)
        HUDChartDrawer.drawText("UP \(up)", at: CGPoint(x: bounds.width - padX - 80, y: 115.5), font: HUDFontCache.mono(size: 8.4, weight: .medium), color: c.tertiaryInk, maxWidth: 80, alignment: .right)
    }

    // MARK: Tab 2 — TOP 4 Processes (Monospace + 8-Dot LED Meter + Red Signal Dot on High-CPU)

    private func renderTopProcesses(ctx: CGContext, c: HUDResolvedColors) {
        let padX: CGFloat = 11.0
        HUDChartDrawer.drawText("TOP 4 // LIVE", at: CGPoint(x: padX, y: 42.5), font: HUDFontCache.mono(size: 8.4, weight: .bold), color: c.tertiaryInk)
        HUDChartDrawer.fillCapsule(ctx, rect: CGRect(x: bounds.width - 80, y: 38.0, width: 70, height: 19.5), color: c.subtleFill)

        let items = topProcesses()
        if items.isEmpty {
            let msg = "SAMPLING…"
            let f = HUDFontCache.mono(size: 9.5, weight: .medium)
            let w = HUDChartDrawer.measureText(msg, font: f).width
            HUDChartDrawer.drawText(msg, at: CGPoint(x: (bounds.width - w) * 0.5, y: 82), font: f, color: c.tertiaryInk)
            return
        }

        let maxCPU = max(10.0, items.map(\.cpuPercent).max() ?? 100.0)
        let maxMem = max(1.0, Double(items.map(\.memoryBytes).max() ?? 1))
        let nameFont = HUDFontCache.rounded(size: 10.2, weight: .medium)
        let cpuFont = HUDFontCache.mono(size: 9.6, weight: sortByMemory ? .regular : .bold)
        let ramFont = HUDFontCache.mono(size: 9.6, weight: sortByMemory ? .bold : .regular)

        for (i, proc) in items.enumerated() {
            let rowY: CGFloat = 60.0 + CGFloat(i) * 18.2
            let isHotTop = (i == 0 && !sortByMemory && proc.cpuPercent >= 55.0)
            let iconRect = CGRect(x: padX, y: rowY + 0.5, width: 13.5, height: 13.5)

            if let cg = ProcessIconCache.cgImage(for: proc.pid) {
                ctx.saveGState()
                ctx.translateBy(x: iconRect.minX, y: iconRect.maxY)
                ctx.scaleBy(x: 1.0, y: -1.0)
                ctx.interpolationQuality = .high
                ctx.draw(cg, in: CGRect(x: 0, y: 0, width: iconRect.width, height: iconRect.height))
                ctx.restoreGState()
            } else {
                HUDChartDrawer.fillCircle(
                    ctx,
                    center: CGPoint(x: iconRect.midX, y: iconRect.midY),
                    radius: isHotTop ? 3.2 : 2.6,
                    color: isHotTop ? c.signal : c.dotMid
                )
            }

            HUDChartDrawer.drawText(proc.name, at: CGPoint(x: padX + 18, y: rowY + 0.5), font: nameFont, color: c.primaryInk, maxWidth: 112)

            if copiedPID == proc.pid {
                C1IconRenderer.draw(.check, in: ctx, rect: CGRect(x: padX + 128, y: rowY + 3, width: 8.5, height: 8.5), lineWidth: 1.4, ink: c.signal, accent: c.signal)
            }

            // 8-Dot Horizontal LED Meter
            let segs = 8
            let ratio = sortByMemory ? Double(proc.memoryBytes) / maxMem : min(1.0, proc.cpuPercent / maxCPU)
            let lit = max(1, min(segs, Int((ratio * Double(segs)).rounded())))
            let dotsStartX = bounds.width - 134.0
            for d in 0 ..< segs {
                let cx = dotsStartX + CGFloat(d) * 5.2
                let col: NSColor
                if d < lit {
                    col = (isHotTop && d >= lit - 2) ? c.signal : c.primaryInk
                } else {
                    col = c.dotOff
                }
                HUDChartDrawer.fillCircle(ctx, center: CGPoint(x: cx, y: rowY + 7.2), radius: 1.6, color: col)
            }

            // CPU%
            let cpuStr = proc.cpuPercent >= 100
                ? String(format: "%.0f%%", proc.cpuPercent)
                : String(format: "%.1f%%", proc.cpuPercent)
            HUDChartDrawer.drawText(
                cpuStr,
                at: CGPoint(x: bounds.width - 89, y: rowY + 1.2),
                font: cpuFont,
                color: sortByMemory ? c.secondaryInk : (isHotTop ? c.signal : c.primaryInk),
                maxWidth: 42,
                alignment: .right
            )

            // RAM
            let ramStr = TelemetryFormatter.formatMemoryBytes(proc.memoryBytes, decimals: 0)
                .replacingOccurrences(of: " MB", with: "M")
                .replacingOccurrences(of: " GB", with: "G")
            HUDChartDrawer.drawText(
                ramStr,
                at: CGPoint(x: bounds.width - 45, y: rowY + 1.2),
                font: ramFont,
                color: sortByMemory ? c.primaryInk : c.secondaryInk,
                maxWidth: 34,
                alignment: .right
            )
        }
    }

    // MARK: Tab 3 — Interactive Scrubbable 60s Waveform + Compact Memory Breakdown

    private func renderWaveformScrub(ctx: CGContext, c: HUDResolvedColors) {
        let snap = frameData.snapshot
        let padX: CGFloat = 11.0
        let hdrFont = HUDFontCache.mono(size: 8.6, weight: .bold)

        let cols = 24
        let slice = Array(frameData.cpuHistory.suffix(cols))
        let pad = max(0, cols - slice.count)

        if let sc = scrubColumn {
            let idx = sc - pad
            let val = (idx >= 0 && idx < slice.count) ? slice[idx] : 0
            let secAgo = (cols - 1 - sc) * 2
            HUDChartDrawer.drawText("T-\(secAgo)S // SCRUB", at: CGPoint(x: padX, y: 41.5), font: hdrFont, color: c.primaryInk)
            let pctStr = String(format: "%.0f%%", val)
            HUDChartDrawer.drawText(pctStr, at: CGPoint(x: bounds.width - padX - 46, y: 41.5), font: hdrFont, color: val >= 62 ? c.signal : c.primaryInk, maxWidth: 46, alignment: .right)
        } else {
            HUDChartDrawer.drawText("60S PULSE", at: CGPoint(x: padX, y: 41.5), font: hdrFont, color: c.tertiaryInk)
            let loadStr = String(format: "LD %.1f · %.1f · %.1f", snap.cpu.loadAverage.oneMinute, snap.cpu.loadAverage.fiveMinutes, snap.cpu.loadAverage.fifteenMinutes)
            HUDChartDrawer.drawText(loadStr, at: CGPoint(x: bounds.width - padX - 140, y: 41.5), font: hdrFont, color: c.secondaryInk, maxWidth: 140, alignment: .right)
        }

        HUDChartDrawer.drawScrubDotWaveform(
            in: ctx,
            rect: waveRect,
            values: frameData.cpuHistory,
            scrubIndex: scrubColumn,
            columns: cols,
            rows: 7,
            colors: c
        )

        // Compact bottom memory breakdown row
        func shortG(_ bytes: UInt64) -> String {
            TelemetryFormatter.formatMemoryBytes(bytes, decimals: 1)
                .replacingOccurrences(of: " GB", with: "G")
                .replacingOccurrences(of: " MB", with: "M")
        }
        let m = snap.memory
        let footFont = HUDFontCache.mono(size: 8.2, weight: .semibold)
        let summary = "APP \(shortG(m.appBytes)) · WIR \(shortG(m.wiredBytes)) · CMP \(shortG(m.compressedBytes)) · SWP \(shortG(m.swapUsedBytes))"
        HUDChartDrawer.drawText(summary, at: CGPoint(x: padX, y: 118.0), font: footFont, color: c.secondaryInk, maxWidth: bounds.width - padX * 2)
    }
}

// MARK: - 4. Slim Bottom Nothing Command Pill

final class WhisperCapsuleButton: FirstClickControlView {
    private var text: String = "KUMA // READY"
    private var mood: BearMoodState = .chill
    private var colors: HUDResolvedColors?
    private var lastSig: String = ""

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityIdentifier("whisperCapsule")
        toolTip = "Cycle through live stats"
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func update(text: String, mood: BearMoodState, colors: HUDResolvedColors) {
        let sig = "\(colors.styleSignature)|\(mood.rawValue)|\(text)"
        self.text = text
        self.mood = mood
        self.colors = colors
        if sig != lastSig {
            lastSig = sig
            invalidateCanvas()
        }
    }

    override func render(in ctx: CGContext) {
        guard let c = colors else { return }
        let bg = isPressed
            ? c.whisperPillFill.blended(withFraction: 0.14, of: .white) ?? c.whisperPillFill
            : c.whisperPillFill
        HUDChartDrawer.fillCapsule(ctx, rect: bounds, color: bg)
        ctx.setStrokeColor(c.tileBorder.cgColor)
        ctx.setLineWidth(0.7)
        ctx.addPath(CGPath(roundedRect: bounds.insetBy(dx: 0.35, dy: 0.35), cornerWidth: bounds.height * 0.5, cornerHeight: bounds.height * 0.5, transform: nil))
        ctx.strokePath()

        // Signature Nothing Red live pulse dot
        let dotCol = (mood == .busy || mood == .overheated) ? c.signal : c.signal.withAlphaComponent(0.85)
        HUDChartDrawer.fillCircle(ctx, center: CGPoint(x: 13.5, y: bounds.midY), radius: 2.75, color: dotCol)

        let font = HUDFontCache.mono(size: 9.6, weight: .semibold)
        let sz = HUDChartDrawer.measureText(text, font: font)
        HUDChartDrawer.drawText(
            text,
            at: CGPoint(x: 22.0, y: (bounds.height - sz.height) * 0.5 - 0.5),
            font: font,
            color: c.whisperInk,
            maxWidth: bounds.width - 52.0
        )

        // Minimal geometric Kuma eyes pair on right
        let eyeY = bounds.midY
        let pupilDX: CGFloat = (mood == .busy) ? 1.4 : 0.6
        let pupilDY: CGFloat = (mood == .chill) ? 0.8 : -0.3
        for ex in [bounds.width - 24.5, bounds.width - 13.0] {
            HUDChartDrawer.fillCircle(ctx, center: CGPoint(x: ex, y: eyeY), radius: 4.7, color: .white)
            HUDChartDrawer.fillCircle(ctx, center: CGPoint(x: ex + pupilDX, y: eyeY + pupilDY), radius: 2.0, color: NSColor(hex: 0x111214))
        }
    }
}

// MARK: - 5. Composed Nothing N1 Home Canvas (Exact Fixed 316 × 388 pt)

final class DashboardCanvasView: CPURenderedView {
    static let canvasSize = NSSize(width: 316, height: 388)
    override var hasOwnDrawing: Bool { false }

    let cpuHeroCard = NothingCPUHeroCardView(frame: CGRect(x: 8, y: 8, width: 179, height: 114))
    let kumaMedallion = GlyphKumaMedallionView(frame: CGRect(x: 194, y: 8, width: 114, height: 114))
    let memoryCard = NothingMemoryRingCardView(frame: CGRect(x: 8, y: 129, width: 146.5, height: 72))
    let coresCard = NothingCoresEqualizerCardView(frame: CGRect(x: 161.5, y: 129, width: 146.5, height: 72))
    let detailDeck = NothingDetailDeckView(frame: CGRect(x: 8, y: 208, width: 300, height: 137))
    let whisperButton = WhisperCapsuleButton(frame: CGRect(x: 8, y: 352, width: 232, height: 28))
    let pinButton = TactileCircleButton(frame: CGRect(x: 246, y: 352, width: 28, height: 28))
    let settingsButton = TactileCircleButton(frame: CGRect(x: 280, y: 352, width: 28, height: 28))

    var onSectionSelected: ((InspectSection) -> Void)?
    var onTogglePin: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onOpenActivityMonitor: (() -> Void)?

    private var whisperIndex: Int = 0
    private var latestFrame: TelemetryFrame = .empty
    private var alertThreshold: Double = 88.0
    private var currentSection: InspectSection = .overview
    private var isPinned: Bool = false
    private var colors: HUDResolvedColors?

    // Zero-extra-CPU stepped Peak-Hold buffers (updated on each regular telemetry tick)
    private var histPeaks: [Double] = []
    private var corePeaks: [Double] = []
    private var lastSampleCount: Int = -1
    private var lastStaticStyleSig: String = ""
    private var lastPinnedState: Bool? = nil
    private var cursorTrackingArea: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: CGRect(origin: .zero, size: Self.canvasSize))

        addSubview(cpuHeroCard)
        addSubview(kumaMedallion)
        addSubview(memoryCard)
        addSubview(coresCard)
        addSubview(detailDeck)
        addSubview(whisperButton)
        addSubview(pinButton)
        addSubview(settingsButton)

        pinButton.setAccessibilityIdentifier("pinButton")
        pinButton.toolTip = "Pin to desktop"
        settingsButton.setAccessibilityIdentifier("settingsButton")
        settingsButton.glyph = .sliders
        settingsButton.toolTip = "Settings"

        cpuHeroCard.onClick = { [weak self] in
            self?.selectSection(.details)
        }
        kumaMedallion.onClick = { [weak self] in
            self?.whisperIndex += 1
            self?.refreshWhisper()
        }
        memoryCard.onClick = { [weak self] in
            self?.selectSection(.details)
        }
        coresCard.onClick = { [weak self] in
            self?.selectSection(.processes)
        }
        detailDeck.onSectionSelected = { [weak self] sec in
            self?.currentSection = sec
            self?.onSectionSelected?(sec)
        }
        detailDeck.onOpenActivityMonitor = { [weak self] in
            self?.onOpenActivityMonitor?()
        }
        whisperButton.onClick = { [weak self] in
            self?.whisperIndex += 1
            self?.refreshWhisper()
        }
        pinButton.onClick = { [weak self] in
            self?.onTogglePin?()
        }
        settingsButton.onClick = { [weak self] in
            self?.onOpenSettings?()
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func setInteractiveActive(_ active: Bool) {
        kumaMedallion.setInteractiveActive(active)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = cursorTrackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        cursorTrackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        let medCenter = CGPoint(x: kumaMedallion.frame.midX, y: kumaMedallion.frame.midY)
        let nx = (pt.x - medCenter.x) / 140.0
        let ny = (pt.y - medCenter.y) / 160.0
        kumaMedallion.updateCursorLook(nx: nx, ny: ny)
        super.mouseMoved(with: event)
    }

    override func mouseExited(with event: NSEvent) {
        kumaMedallion.resetCursorLook()
        super.mouseExited(with: event)
    }

    func selectSection(_ section: InspectSection, notify: Bool = true) {
        currentSection = section
        detailDeck.tabBar.selectedSection = section
        if let c = colors {
            detailDeck.update(section: section, frameData: latestFrame, colors: c)
        }
        if notify {
            onSectionSelected?(section)
        }
    }

    func update(
        frameData: TelemetryFrame,
        section: InspectSection,
        isPinned: Bool,
        alertThreshold: Double,
        colors: HUDResolvedColors
    ) {
        self.latestFrame = frameData
        self.currentSection = section
        self.isPinned = isPinned
        self.alertThreshold = alertThreshold
        self.colors = colors

        // Update peak-hold buffers ONLY when a genuinely new sample arrives (0% extra timer CPU!)
        if frameData.sampleCount != lastSampleCount {
            lastSampleCount = frameData.sampleCount
            updatePeakHoldBuffers(from: frameData)
        }

        let snap = frameData.snapshot
        let mood = BearMoodState.evaluate(from: snap, alertThreshold: alertThreshold)

        cpuHeroCard.update(frameData: frameData, mood: mood, histPeaks: histPeaks, colors: colors)
        kumaMedallion.update(
            mood: mood,
            cpuFraction: snap.cpu.totalUsage / 100.0,
            gpuFraction: snap.gpu.deviceUtilization / 100.0,
            ramFraction: snap.memory.usagePercent / 100.0,
            colors: colors
        )
        memoryCard.update(memory: snap.memory, colors: colors)
        coresCard.update(cpu: snap.cpu, corePeaks: corePeaks, colors: colors)
        detailDeck.update(section: section, frameData: frameData, colors: colors)

        let styleChanged = (colors.styleSignature != lastStaticStyleSig)
        if styleChanged || lastPinnedState != isPinned {
            lastPinnedState = isPinned
            pinButton.glyph = isPinned ? .pinFilled : .pin
            pinButton.isActive = isPinned
            pinButton.activeTint = colors.signal
            pinButton.colors = colors
            pinButton.toolTip = isPinned ? "Unpin from desktop" : "Pin to desktop"
        }
        if styleChanged {
            lastStaticStyleSig = colors.styleSignature
            settingsButton.activeTint = colors.signal
            settingsButton.colors = colors
        }

        refreshWhisper()
    }

    private func updatePeakHoldBuffers(from frame: TelemetryFrame) {
        // 16-column CPU history peak-hold decay
        let recent = Array(frame.cpuHistory.suffix(16))
        if histPeaks.count != recent.count {
            histPeaks = recent
        } else {
            for i in 0 ..< recent.count {
                histPeaks[i] = max(recent[i], histPeaks[i] - 7.0)
            }
        }

        // 12-band per-core peak-hold decay
        let rawCores = frame.snapshot.cpu.perCoreUsage
        let bands: [Double]
        if rawCores.count <= 12 {
            bands = rawCores
        } else {
            let chunk = max(1, rawCores.count / 12)
            bands = (0 ..< 12).map { i in
                let st = i * chunk
                let ed = (i == 11) ? rawCores.count : min(rawCores.count, st + chunk)
                let sl = rawCores[st ..< ed]
                return sl.isEmpty ? 0 : sl.reduce(0, +) / Double(sl.count)
            }
        }
        if corePeaks.count != bands.count {
            corePeaks = bands
        } else {
            for i in 0 ..< bands.count {
                corePeaks[i] = max(bands[i], corePeaks[i] - 9.0)
            }
        }
    }

    private func refreshWhisper() {
        guard let c = colors else { return }
        let mood = BearMoodState.evaluate(from: latestFrame.snapshot, alertThreshold: alertThreshold)
        let tag = mood.compactTelemetryTag(
            snapshot: latestFrame.snapshot,
            topProcess: latestFrame.processes.topByCPU.first,
            index: whisperIndex
        )
        whisperButton.update(text: tag, mood: mood, colors: c)
    }
}
