import AppKit
import CoreGraphics
import BioCore

/// Loads Bio's existing S3-B Swiss Negative-Space App Logo (`BioAppIcon.png` / `AppIcon.icns`)
/// once and caches the `CGImage` for zero-overhead CPU rendering in Onboarding & Move Guard UI.
@MainActor
enum BioBrandIconLoader {
    private static var cachedImage: CGImage?
    private static var didAttemptLoad = false

    static func cgImage() -> CGImage? {
        if didAttemptLoad { return cachedImage }
        didAttemptLoad = true

        // 1. Bundled PNG in Contents/Resources/Brand/BioAppIcon.png
        if let url = Bundle.main.url(forResource: "BioAppIcon", withExtension: "png", subdirectory: "Brand"),
           let cg = loadPNG(at: url)
        {
            cachedImage = cg
            return cg
        }

        // 2. Bundled AppIcon.icns in Contents/Resources/
        if let icnsURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let nsImg = NSImage(contentsOf: icnsURL),
           let cg = rasterize(nsImg, pixels: 256)
        {
            cachedImage = cg
            return cg
        }

        // 3. Development workspace fallback (e.g. `swift run` or offline CLI preview)
        let candidateRoots: [URL] = [
            Bundle.main.bundleURL,
            Bundle.main.bundleURL.deletingLastPathComponent(),
            Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent(),
            Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent(),
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        ]
        for root in candidateRoots {
            let candidate = root.appendingPathComponent("Resources/Brand/BioAppIcon.png")
            if FileManager.default.fileExists(atPath: candidate.path),
               let cg = loadPNG(at: candidate)
            {
                cachedImage = cg
                return cg
            }
        }

        // 4. Final fallback to NSApplication's live icon when running inside Bio.app
        if Bundle.main.bundleURL.pathExtension == "app",
           let appImg = NSApp.applicationIconImage,
           let cg = rasterize(appImg, pixels: 256)
        {
            cachedImage = cg
            return cg
        }

        return nil
    }

    /// Draws the cached Bio App Logo right-side-up inside a flipped (`isFlipped == true`) `CGContext`.
    static func drawInFlippedContext(_ ctx: CGContext, rect: CGRect) {
        guard let cg = cgImage() else { return }
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1.0, y: -1.0)
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(origin: .zero, size: rect.size))
        ctx.restoreGState()
    }

    private static func loadPNG(at url: URL) -> CGImage? {
        guard let data = try? Data(contentsOf: url),
              let rep = NSBitmapImageRep(data: data)
        else { return nil }
        return rep.cgImage
    }

    private static func rasterize(_ image: NSImage, pixels: Int) -> CGImage? {
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(
            data: nil,
            width: pixels,
            height: pixels,
            bitsPerComponent: 8,
            bytesPerRow: pixels * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .high
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }
}

/// First-Launch Welcome & Menu Bar Spotlight Canvas hosted inside the exact `316 × 388 pt`
/// unified Liquid Glass panel (zero resize drift, Pure-AppKit CPU rendering, 0 fps idle overhead).
final class OnboardingCanvasView: CPURenderedView {
    var onComplete: (() -> Void)?

    private let settings: AppSettings
    private let statusBarRenderer = StatusBarHUDRenderer()
    private var latestFrame: TelemetryFrame = .empty
    private var colors: HUDResolvedColors?

    let launchSwitch = CapsuleSwitchView(frame: CGRect(x: 266, y: 179, width: 30, height: 17))
    let styleButtons: [(StatusBarStyle, TactilePillButton)]
    let startButton = TactilePillButton(frame: CGRect(x: 8, y: 336, width: 300, height: 44))

    // Exact 316 × 388 pt concentric card geometry matching Dashboard & Settings (`8pt` outer margin)
    private let spotlightBarRect = CGRect(x: 8, y: 8, width: 300, height: 28)
    private let heroCardRect = CGRect(x: 8, y: 43, width: 300, height: 112)
    private let launchCardRect = CGRect(x: 8, y: 162, width: 300, height: 50)
    private let styleCardRect = CGRect(x: 8, y: 219, width: 300, height: 108)
    private let miniMenuBarRect = CGRect(x: 18, y: 249, width: 280, height: 30)

    init(settings: AppSettings) {
        self.settings = settings
        let featuredStyles: [StatusBarStyle] = [.bearIcon, .monoWave, .minimalText]
        self.styleButtons = featuredStyles.map { ($0, TactilePillButton()) }
        super.init(frame: CGRect(origin: .zero, size: DashboardCanvasView.canvasSize))
        setupControls()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    private func setupControls() {
        launchSwitch.setAccessibilityIdentifier("onboardingLaunchSwitch")
        launchSwitch.onClick = { [weak self] in
            self?.settings.launchAtLogin.toggle()
            self?.refreshState()
        }
        addSubview(launchSwitch)

        let gap: CGFloat = 5.0
        let btnW = (280.0 - gap * CGFloat(styleButtons.count - 1)) / CGFloat(styleButtons.count)
        for (idx, pair) in styleButtons.enumerated() {
            let (style, btn) = pair
            btn.frame = CGRect(
                x: 18 + CGFloat(idx) * (btnW + gap),
                y: 288,
                width: btnW,
                height: 28
            )
            btn.title = style.displayName
            btn.fontSize = 10.2
            btn.isCapsule = false
            btn.cornerRadius = 9.0
            btn.showSelectedRedDot = true
            btn.setAccessibilityIdentifier("onboardingStyle_\(style.rawValue)")
            btn.onClick = { [weak self] in
                self?.settings.statusBarStyle = style
                self?.refreshState()
            }
            addSubview(btn)
        }

        // Concentric outer corner radius: sheet 24pt - 8pt margin = 16pt!
        startButton.title = "Start Monitoring  →"
        startButton.fontSize = 12.2
        startButton.isCapsule = false
        startButton.cornerRadius = 16.0
        startButton.isSelected = true
        startButton.setAccessibilityIdentifier("onboardingStartButton")
        startButton.onClick = { [weak self] in
            self?.onComplete?()
        }
        addSubview(startButton)
    }

    func update(frameData: TelemetryFrame, colors: HUDResolvedColors) {
        self.latestFrame = frameData
        self.colors = colors
        refreshState()
    }

    func refreshState() {
        guard let c = colors else { return }

        launchSwitch.colors = c
        launchSwitch.accentTint = c.signal
        launchSwitch.isOn = settings.launchAtLogin

        for (style, btn) in styleButtons {
            btn.colors = c
            btn.accentTint = c.signal
            btn.isSelected = (settings.statusBarStyle == style)
        }

        startButton.colors = c
        startButton.customFill = c.signal
        startButton.customTextColor = (settings.theme == .obsidianSmoke) ? c.softInkInverse : NSColor.white

        invalidateCanvas()
    }

    override func render(in ctx: CGContext) {
        guard let c = colors else { return }

        // 1. Top Menu Bar Spotlight Indicator Strip
        HUDChartDrawer.fillNothingTile(ctx, rect: spotlightBarRect, radius: 14, colors: c)
        HUDChartDrawer.fillCircle(ctx, center: CGPoint(x: 21, y: spotlightBarRect.midY), radius: 5.0, color: c.signal.withAlphaComponent(0.24))
        HUDChartDrawer.fillCircle(ctx, center: CGPoint(x: 21, y: spotlightBarRect.midY), radius: 2.7, color: c.signal)
        HUDChartDrawer.drawText(
            "↑ Click Bio to open it. Right-click for options.",
            at: CGPoint(x: 31, y: spotlightBarRect.minY + 7.5),
            font: HUDFontCache.rounded(size: 9.8, weight: .medium),
            color: c.primaryInk,
            maxWidth: 268
        )

        // 2. Hero Welcome Card with Existing Bio S3-B App Logo
        HUDChartDrawer.fillNothingTile(ctx, rect: heroCardRect, radius: 17, colors: c)

        // Subtle Nothing micro-dot matrix texture on upper-right corner of Hero Card
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: heroCardRect, cornerWidth: 17, cornerHeight: 17, transform: nil))
        ctx.clip()
        let dotCol = c.isDark ? NSColor(white: 1.0, alpha: 0.055) : NSColor(hex: 0x111214, alpha: 0.055)
        for gx in stride(from: heroCardRect.maxX - 96, through: heroCardRect.maxX - 10, by: 9.0) {
            for gy in stride(from: heroCardRect.minY + 10, through: heroCardRect.minY + 56, by: 9.0) {
                HUDChartDrawer.fillCircle(ctx, center: CGPoint(x: gx, y: gy), radius: 0.85, color: dotCol)
            }
        }
        ctx.restoreGState()

        // Existing Bio App Logo (68×68 pt, optical ~57×57 squircle inside built-in 8% shadow margin)
        let logoRect = CGRect(x: 16, y: 54, width: 68, height: 68)
        BioBrandIconLoader.drawInFlippedContext(ctx, rect: logoRect)

        // Hero Copy
        HUDChartDrawer.fillCircle(ctx, center: CGPoint(x: 94.5, y: 61.5), radius: 2.3, color: c.signal)
        HUDChartDrawer.drawText(
            "WELCOME // BIO",
            at: CGPoint(x: 101, y: 55.5),
            font: HUDFontCache.mono(size: 9.2, weight: .bold),
            color: c.signal
        )
        HUDChartDrawer.drawText(
            "Bio is in your menu bar",
            at: CGPoint(x: 92, y: 71.5),
            font: HUDFontCache.rounded(size: 15.0, weight: .bold),
            color: c.primaryInk,
            maxWidth: 206
        )
        HUDChartDrawer.drawText(
            "Built for Apple silicon.",
            at: CGPoint(x: 92, y: 94.0),
            font: HUDFontCache.rounded(size: 10.0, weight: .regular),
            color: c.secondaryInk,
            maxWidth: 206
        )
        HUDChartDrawer.drawText(
            "Check CPU, memory and more at a glance.",
            at: CGPoint(x: 92, y: 108.5),
            font: HUDFontCache.rounded(size: 10.0, weight: .regular),
            color: c.secondaryInk,
            maxWidth: 206
        )

        HUDChartDrawer.drawDashedDivider(ctx, y: 129.0, minX: 18, maxX: 298, color: c.divider)

        // Architectural Spec Tags along bottom of Hero Card
        let specFont = HUDFontCache.mono(size: 8.5, weight: .semibold)
        let specs = ["APPLE SILICON", "PURE APPKIT", "LIGHT & DARK"]
        var sx: CGFloat = 20
        for (idx, label) in specs.enumerated() {
            HUDChartDrawer.fillCircle(ctx, center: CGPoint(x: sx + 2, y: 141.5), radius: 1.7, color: idx == 0 ? c.signal : c.tertiaryInk)
            HUDChartDrawer.drawText(label, at: CGPoint(x: sx + 7, y: 135.5), font: specFont, color: c.secondaryInk)
            sx += HUDChartDrawer.measureText(label, font: specFont).width + 21
        }

        // 3. Quick-Setup Card 1: Launch at Login
        HUDChartDrawer.fillNothingTile(ctx, rect: launchCardRect, radius: 17, colors: c)
        HUDChartDrawer.drawText(
            "Launch at Login",
            at: CGPoint(x: 18, y: 171.5),
            font: HUDFontCache.rounded(size: 11.2, weight: .semibold),
            color: c.primaryInk
        )
        let launchCaption = settings.launchAtLoginStatusNote ?? "Start Bio automatically when you log in."
        HUDChartDrawer.drawText(
            launchCaption,
            at: CGPoint(x: 18, y: 188.5),
            font: HUDFontCache.rounded(size: 9.2, weight: .regular),
            color: c.secondaryInk,
            maxWidth: 238
        )

        // 4. Quick-Setup Card 2: Live Status Bar Style Picker + Embedded Menu Bar Preview
        HUDChartDrawer.fillNothingTile(ctx, rect: styleCardRect, radius: 17, colors: c)
        HUDChartDrawer.drawText(
            "Choose a Menu Bar Style",
            at: CGPoint(x: 18, y: 228.5),
            font: HUDFontCache.rounded(size: 11.0, weight: .semibold),
            color: c.primaryInk
        )
        HUDChartDrawer.fillCircle(ctx, center: CGPoint(x: 243, y: 235.0), radius: 2.1, color: c.signal)
        HUDChartDrawer.drawText(
            "Live view",
            at: CGPoint(x: 249, y: 229.0),
            font: HUDFontCache.rounded(size: 9.2, weight: .semibold),
            color: c.signal
        )

        // Embedded miniature macOS Menu Bar showing the REAL StatusBarHUDRenderer output!
        let barFill = c.isDark ? NSColor(hex: 0x0D0F13, alpha: 0.92) : NSColor(hex: 0xE7E9EE, alpha: 0.96)
        HUDChartDrawer.fillRoundedRect(ctx, rect: miniMenuBarRect, radius: 9.5, color: barFill)
        ctx.setStrokeColor(c.tileBorder.cgColor)
        ctx.setLineWidth(0.7)
        ctx.addPath(CGPath(roundedRect: miniMenuBarRect.insetBy(dx: 0.35, dy: 0.35), cornerWidth: 9.5, cornerHeight: 9.5, transform: nil))
        ctx.strokePath()

        // Left subtle label
        HUDChartDrawer.drawText(
            "MENU BAR",
            at: CGPoint(x: miniMenuBarRect.minX + 9, y: miniMenuBarRect.minY + 9.5),
            font: HUDFontCache.mono(size: 8.2, weight: .semibold),
            color: c.tertiaryInk
        )

        // Right simulated clock
        let clockStr = "09:41"
        let clockFont = HUDFontCache.rounded(size: 10.2, weight: .semibold, tabular: true)
        let clockW = HUDChartDrawer.measureText(clockStr, font: clockFont).width
        HUDChartDrawer.drawText(
            clockStr,
            at: CGPoint(x: miniMenuBarRect.maxX - clockW - 10, y: miniMenuBarRect.minY + 8.5),
            font: clockFont,
            color: c.secondaryInk
        )

        // Real StatusBarHUDRenderer widget pill highlighted right next to the clock!
        let previewSnap = makePreviewSnapshotIfNeeded(from: latestFrame)
        let rendered = statusBarRenderer.render(
            snapshot: previewSnap.snapshot,
            cpuHistory: previewSnap.history,
            settings: settings,
            isDarkMenuBar: c.isDark,
            asTemplate: false
        )
        let imgSize = rendered.image.size
        let pillPadX: CGFloat = 6
        let pillW = min(miniMenuBarRect.width - 115, imgSize.width + pillPadX * 2)
        let pillH: CGFloat = 22
        let pillX = miniMenuBarRect.maxX - clockW - 18 - pillW
        let pillY = miniMenuBarRect.midY - pillH * 0.5
        let highlightRect = CGRect(x: pillX, y: pillY, width: pillW, height: pillH)

        let highlightFill = c.signal.withAlphaComponent(c.isDark ? 0.16 : 0.10)
        HUDChartDrawer.fillRoundedRect(ctx, rect: highlightRect, radius: 6.5, color: highlightFill)
        ctx.setStrokeColor(c.signal.withAlphaComponent(c.isDark ? 0.52 : 0.38).cgColor)
        ctx.setLineWidth(0.8)
        ctx.addPath(CGPath(roundedRect: highlightRect.insetBy(dx: 0.4, dy: 0.4), cornerWidth: 6.5, cornerHeight: 6.5, transform: nil))
        ctx.strokePath()

        let drawW = min(imgSize.width, pillW - pillPadX * 2)
        let drawH = imgSize.height
        let drawRect = NSRect(
            x: highlightRect.midX - drawW * 0.5,
            y: highlightRect.midY - drawH * 0.5,
            width: drawW,
            height: drawH
        )
        rendered.image.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0, respectFlipped: true, hints: nil)
    }

    private func makePreviewSnapshotIfNeeded(from frame: TelemetryFrame) -> (snapshot: SystemSnapshot, history: [Double]) {
        if frame.sampleCount > 0 {
            return (frame.snapshot, frame.cpuHistory)
        }
        let mem = MemoryMetrics(
            totalBytes: 32 * 1024 * 1024 * 1024,
            usedBytes: 18 * 1024 * 1024 * 1024,
            appBytes: 11 * 1024 * 1024 * 1024,
            wiredBytes: 4 * 1024 * 1024 * 1024,
            compressedBytes: 3 * 1024 * 1024 * 1024,
            cachedBytes: 6 * 1024 * 1024 * 1024,
            freeBytes: 14 * 1024 * 1024 * 1024,
            swapTotalBytes: 0,
            swapUsedBytes: 0,
            pressure: .nominal
        )
        let cpu = CPUMetrics(
            totalUsage: 24,
            userUsage: 18,
            systemUsage: 6,
            idleUsage: 76,
            perCoreUsage: [22, 26, 20, 28],
            clusters: [],
            loadAverage: .zero,
            modelName: "Apple Silicon",
            physicalCores: 12,
            logicalCores: 12
        )
        let snap = SystemSnapshot(
            timestamp: Date(),
            cpu: cpu,
            memory: mem,
            gpu: .unavailable,
            network: .empty,
            disk: .empty,
            power: PowerAndThermalMetrics(thermalLevel: .nominal, uptimeSeconds: 3600, battery: nil)
        )
        return (snap, [14, 18, 22, 19, 25, 21, 24, 28, 23, 24])
    }
}
