import AppKit
import BioCore

/// Pure AppKit Nothing OS 3.0 Settings Canvas locked to the EXACT same `316 × 388 pt` unified geometry as Home.
final class SettingsCanvasView: CPURenderedView {
    var onClose: (() -> Void)?
    var onOpenActivityMonitor: (() -> Void)?
    var onQuit: (() -> Void)?

    private let settings: AppSettings
    private var colors: HUDResolvedColors?

    let closeButton = TactileCircleButton(frame: CGRect(x: 274, y: 12, width: 26, height: 26))
    #if BIO_SPARKLE
    let updatesButton = TactilePillButton(frame: CGRect(x: 184, y: 14, width: 82, height: 22))
    #endif
    let appearanceButtons: [(AppearanceMode, TactilePillButton)]
    let themeButtons: [(HUDThemePreset, TactilePillButton)]
    let styleButtons: [(StatusBarStyle, TactilePillButton)]
    let cpuChip = TactilePillButton()
    let memChip = TactilePillButton()
    let netChip = TactilePillButton()
    let gpuChip = TactilePillButton()
    let cadenceButtons: [(RefreshInterval, TactilePillButton)]
    let launchSwitch = CapsuleSwitchView(frame: CGRect(x: 269, y: 311, width: 30, height: 17))
    let activityMonitorButton = TactilePillButton()
    let quitButton = TactilePillButton()

    // Exact 388 pt concentric card geometry matching Nothing N1 Home (`8pt` margin, `300pt` width)
    private let headerRect = CGRect(x: 8, y: 8, width: 300, height: 34)
    private let appearanceCardRect = CGRect(x: 8, y: 49, width: 300, height: 96)
    private let statusBarCardRect = CGRect(x: 8, y: 152, width: 300, height: 116)
    private let cadenceCardRect = CGRect(x: 8, y: 275, width: 300, height: 105)

    init(settings: AppSettings) {
        self.settings = settings
        self.appearanceButtons = AppearanceMode.allCases.map { ($0, TactilePillButton()) }
        self.themeButtons = HUDThemePreset.allCases.map { ($0, TactilePillButton()) }
        self.styleButtons = StatusBarStyle.allCases.map { ($0, TactilePillButton()) }
        self.cadenceButtons = RefreshInterval.allCases.map { ($0, TactilePillButton()) }

        super.init(frame: CGRect(origin: .zero, size: DashboardCanvasView.canvasSize))
        setupControls()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    private func setupControls() {
        closeButton.glyph = .close
        closeButton.setAccessibilityIdentifier("settingsCloseButton")
        closeButton.toolTip = "Back"
        closeButton.onClick = { [weak self] in self?.onClose?() }
        addSubview(closeButton)
        #if BIO_SPARKLE
        updatesButton.title = "Updates…"
        updatesButton.fontSize = 10.2
        updatesButton.toolTip = "Check for updates or change the daily check setting"
        updatesButton.setAccessibilityIdentifier("updatesButton")
        updatesButton.setAccessibilityLabel("Software Updates")
        addSubview(updatesButton)
        #endif

        // Appearance buttons
        let appWidths: [CGFloat] = [58, 43, 43]
        var ax: CGFloat = 308 - 10 - appWidths.reduce(0, +) - 6
        for (idx, pair) in appearanceButtons.enumerated() {
            let (mode, btn) = pair
            btn.frame = CGRect(x: ax, y: 57, width: appWidths[idx], height: 21)
            btn.title = mode.displayName
            btn.fontSize = 9.6
            btn.isCapsule = true
            btn.setAccessibilityIdentifier("appearance_\(mode.rawValue)")
            btn.onClick = { [weak self] in
                self?.settings.appearanceMode = mode
                self?.refreshState()
            }
            addSubview(btn)
            ax += appWidths[idx] + 3
        }

        // Theme palette buttons
        let themeGap: CGFloat = 5.0
        let themeW = (300.0 - 20.0 - themeGap * 2) / 3.0
        for (idx, pair) in themeButtons.enumerated() {
            let (preset, btn) = pair
            btn.frame = CGRect(x: 18 + CGFloat(idx) * (themeW + themeGap), y: 111, width: themeW, height: 25)
            btn.title = preset.displayName
            btn.fontSize = 9.5
            btn.isCapsule = false
            btn.cornerRadius = 9.0
            btn.setAccessibilityIdentifier("theme_\(preset.rawValue)")
            btn.onClick = { [weak self] in
                self?.settings.theme = preset
                self?.refreshState()
            }
            addSubview(btn)
        }

        // Status bar styles 2×2 grid
        let styleGap: CGFloat = 5.0
        let styleW = (300.0 - 20.0 - styleGap) / 2.0
        for (idx, pair) in styleButtons.enumerated() {
            let (style, btn) = pair
            let col = idx % 2
            let row = idx / 2
            btn.frame = CGRect(
                x: 18 + CGFloat(col) * (styleW + styleGap),
                y: 180 + CGFloat(row) * 29.5,
                width: styleW,
                height: 24.5
            )
            btn.title = style.displayName
            btn.fontSize = 10.2
            btn.isCapsule = false
            btn.cornerRadius = 9.0
            btn.showSelectedRedDot = true
            btn.setAccessibilityIdentifier("sbStyle_\(style.rawValue)")
            btn.onClick = { [weak self] in
                self?.settings.statusBarStyle = style
                self?.refreshState()
            }
            addSubview(btn)
        }

        // 4 Metric chips
        let chipGap: CGFloat = 5.0
        let chipW = (300.0 - 20.0 - chipGap * 3) / 4.0
        let chips: [(TactilePillButton, String, String, () -> Void)] = [
            (cpuChip, "CPU", "chipCPU", { [weak self] in self?.settings.showCPUInStatusBar.toggle(); self?.refreshState() }),
            (memChip, "Memory", "chipMEM", { [weak self] in self?.settings.showMemoryInStatusBar.toggle(); self?.refreshState() }),
            (netChip, "Network", "chipNET", { [weak self] in self?.settings.showNetworkInStatusBar.toggle(); self?.refreshState() }),
            (gpuChip, "GPU", "chipGPU", { [weak self] in self?.settings.showGPUInStatusBar.toggle(); self?.refreshState() })
        ]
        for (idx, item) in chips.enumerated() {
            let btn = item.0
            btn.frame = CGRect(x: 18 + CGFloat(idx) * (chipW + chipGap), y: 240, width: chipW, height: 20.5)
            btn.title = item.1
            btn.fontSize = 9.8
            btn.isCapsule = true
            btn.setAccessibilityIdentifier(item.2)
            btn.onClick = item.3
            addSubview(btn)
        }

        // Refresh cadence buttons
        let cadW: CGFloat = 29
        var cx: CGFloat = 308 - 10 - cadW * 3 - 7
        for pair in cadenceButtons {
            let (interval, btn) = pair
            btn.frame = CGRect(x: cx, y: 284, width: cadW, height: 19.5)
            btn.title = interval.label
            btn.fontSize = 9.8
            btn.useMonoFont = true
            btn.isCapsule = true
            btn.setAccessibilityIdentifier("cadence_\(interval.label)")
            btn.onClick = { [weak self] in
                self?.settings.refreshInterval = interval
                self?.refreshState()
            }
            addSubview(btn)
            cx += cadW + 3.5
        }

        launchSwitch.setAccessibilityIdentifier("launchAtLoginSwitch")
        launchSwitch.onClick = { [weak self] in
            self?.settings.launchAtLogin.toggle()
            self?.refreshState()
        }
        addSubview(launchSwitch)

        let actGap: CGFloat = 7.0
        let actW = (300.0 - 20.0 - actGap) / 2.0
        activityMonitorButton.frame = CGRect(x: 18, y: 347, width: actW, height: 24.5)
        activityMonitorButton.title = "Activity Monitor"
        activityMonitorButton.fontSize = 10.2
        activityMonitorButton.isCapsule = true
        activityMonitorButton.setAccessibilityIdentifier("activityMonitorButton")
        activityMonitorButton.onClick = { [weak self] in self?.onOpenActivityMonitor?() }
        addSubview(activityMonitorButton)

        quitButton.frame = CGRect(x: 18 + actW + actGap, y: 347, width: actW, height: 24.5)
        quitButton.title = "Quit Bio"
        quitButton.fontSize = 10.2
        quitButton.isCapsule = true
        quitButton.setAccessibilityIdentifier("quitAppButton")
        quitButton.onClick = { [weak self] in self?.onQuit?() }
        addSubview(quitButton)
    }

    func update(colors: HUDResolvedColors) {
        self.colors = colors
        refreshState()
    }

    func refreshState() {
        guard let c = colors else { return }

        #if BIO_SPARKLE
        updatesButton.colors = c
        updatesButton.customFill = c.subtleFill
        updatesButton.customTextColor = c.primaryInk
        #endif
        closeButton.colors = c
        closeButton.activeTint = c.signal

        for (mode, btn) in appearanceButtons {
            btn.colors = c
            btn.accentTint = c.signal
            btn.isSelected = (settings.appearanceMode == mode)
        }

        for (preset, btn) in themeButtons {
            let p = HUDPalette.palette(for: preset).colors(isDark: c.isDark)
            let sel = (settings.theme == preset)
            btn.colors = c
            btn.accentTint = p.signal
            btn.swatchColors = [(sel && preset == .obsidianSmoke) ? c.softInkInverse : p.signal]
            btn.isSelected = sel
        }

        for (style, btn) in styleButtons {
            btn.colors = c
            btn.accentTint = c.signal
            btn.isSelected = (settings.statusBarStyle == style)
        }

        cpuChip.colors = c; cpuChip.accentTint = c.signal; cpuChip.isSelected = settings.showCPUInStatusBar
        memChip.colors = c; memChip.accentTint = c.signal; memChip.isSelected = settings.showMemoryInStatusBar
        netChip.colors = c; netChip.accentTint = c.signal; netChip.isSelected = settings.showNetworkInStatusBar
        gpuChip.colors = c; gpuChip.accentTint = c.signal; gpuChip.isSelected = settings.showGPUInStatusBar

        for (interval, btn) in cadenceButtons {
            btn.colors = c
            btn.accentTint = c.signal
            btn.isSelected = (settings.refreshInterval == interval)
        }

        launchSwitch.colors = c
        launchSwitch.accentTint = c.signal
        launchSwitch.isOn = settings.launchAtLogin

        activityMonitorButton.colors = c
        activityMonitorButton.customFill = c.subtleFill
        activityMonitorButton.customTextColor = c.primaryInk

        quitButton.colors = c
        quitButton.customFill = c.alert.withAlphaComponent(c.isDark ? 0.20 : 0.12)
        quitButton.customTextColor = c.alert

        invalidateCanvas()
    }

    override func render(in ctx: CGContext) {
        guard let c = colors else { return }

        HUDChartDrawer.fillNothingTile(ctx, rect: headerRect, radius: 17, colors: c)
        HUDChartDrawer.fillNothingTile(ctx, rect: appearanceCardRect, radius: 17, colors: c)
        HUDChartDrawer.fillNothingTile(ctx, rect: statusBarCardRect, radius: 17, colors: c)
        HUDChartDrawer.fillNothingTile(ctx, rect: cadenceCardRect, radius: 17, colors: c)

        // Header: Red dot + "BIO // SETTINGS"
        HUDChartDrawer.fillCircle(ctx, center: CGPoint(x: 20, y: 25), radius: 2.75, color: c.signal)
        HUDChartDrawer.drawText("BIO // SETTINGS", at: CGPoint(x: 28, y: 19), font: HUDFontCache.mono(size: 10.2, weight: .bold), color: c.primaryInk)

        let secFont = HUDFontCache.rounded(size: 10.2, weight: .semibold)
        HUDChartDrawer.drawText("Appearance", at: CGPoint(x: 18, y: 60.5), font: secFont, color: c.secondaryInk)
        HUDChartDrawer.drawDashedDivider(ctx, y: 85.0, minX: 18, maxX: 298, color: c.divider)
        HUDChartDrawer.drawText("Accent Color", at: CGPoint(x: 18, y: 92.5), font: secFont, color: c.secondaryInk)

        HUDChartDrawer.drawText("Menu Bar Style", at: CGPoint(x: 18, y: 161.5), font: secFont, color: c.secondaryInk)

        let rowFont = HUDFontCache.rounded(size: 10.8, weight: .medium)
        HUDChartDrawer.drawText("Refresh Interval", at: CGPoint(x: 18, y: 286.5), font: rowFont, color: c.primaryInk)
        HUDChartDrawer.drawText("Launch at Login", at: CGPoint(x: 18, y: 312.5), font: rowFont, color: c.primaryInk)

        if let note = settings.launchAtLoginStatusNote, !note.isEmpty {
            HUDChartDrawer.drawText(
                note,
                at: CGPoint(x: 18, y: 328.0),
                font: HUDFontCache.rounded(size: 8.5, weight: .regular),
                color: c.tertiaryInk,
                maxWidth: 280
            )
        }

        HUDChartDrawer.drawDashedDivider(ctx, y: 339.5, minX: 18, maxX: 298, color: c.divider)
    }
}
