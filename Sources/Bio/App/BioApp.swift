import AppKit
import Foundation
import BioCore

@MainActor
final class BioAppDelegate: NSObject, NSApplicationDelegate {
    private var settings: AppSettings?
    private var engine: TelemetryEngine?
    private var statusBarController: StatusBarController?
    private var locationGuard: InstallLocationGuard?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let appSettings = AppSettings()
        self.settings = appSettings

        if InstallLocationGuard.shouldPromptForCurrentBundle() {
            let guardController = InstallLocationGuard()
            self.locationGuard = guardController
            guardController.present(settings: appSettings) { [weak self] in
                self?.locationGuard = nil
                self?.startMonitor(settings: appSettings)
            }
            return
        }

        startMonitor(settings: appSettings)
    }

    private func startMonitor(settings appSettings: AppSettings) {
        let telemetryEngine = TelemetryEngine(settings: appSettings)
        let controller = StatusBarController(engine: telemetryEngine)

        self.engine = telemetryEngine
        self.statusBarController = controller

        telemetryEngine.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        locationGuard?.dismiss()
        engine?.stop()
    }
}

@main
enum BioMain {
    static func main() {
        let args = CommandLine.arguments
        if args.contains("--snapshot") {
            runDiagnosticSnapshot()
            return
        }
        if args.contains("--stress-test") {
            let passed = MainActor.assumeIsolated {
                let app = NSApplication.shared
                app.setActivationPolicy(.prohibited)
                let suite = UserDefaults(suiteName: "com.bio.stress.\(UUID().uuidString)") ?? .standard
                let settings = AppSettings(defaults: suite)
                let engine = TelemetryEngine(settings: settings)
                let controller = StatusBarController(engine: engine, installStatusItem: false)
                engine.start()
                let ok = controller.runStressTest()
                engine.stop()
                return ok
            }
            exit(passed ? 0 : 1)
        }
        if let idx = args.firstIndex(of: "--render-preview"), idx + 1 < args.count {
            let outputDir = args[idx + 1]
            MainActor.assumeIsolated {
                renderPreviewSnapshots(to: outputDir)
            }
            return
        }
        if let idx = args.firstIndex(of: "--render-installer-preview"), idx + 1 < args.count {
            let outputDir = args[idx + 1]
            MainActor.assumeIsolated {
                renderInstallerPreviewSnapshots(to: outputDir)
            }
            return
        }
        if let idx = args.firstIndex(of: "--render-metal-proof"), idx + 1 < args.count {
            let outPath = args[idx + 1]
            MainActor.assumeIsolated {
                let app = NSApplication.shared
                app.setActivationPolicy(.prohibited)
                MetalSpatialKumaView.renderOffscreenProofSheet(to: URL(fileURLWithPath: outPath))
            }
            return
        }

        MainActor.assumeIsolated {
            let app = NSApplication.shared
            let delegate = BioAppDelegate()
            app.delegate = delegate
            app.run()
        }
    }

    // MARK: - Pure AppKit Offline Preview Renderer

    @MainActor
    private static func renderPreviewSnapshots(to outputDir: String) {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let dirURL = URL(fileURLWithPath: outputDir, isDirectory: true)
        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)

        let suite = UserDefaults(suiteName: "com.bio.preview.\(UUID().uuidString)") ?? .standard
        let settings = AppSettings(defaults: suite)
        let engine = TelemetryEngine(settings: settings)

        _ = engine.collectOnceSynchronously(includeProcesses: false)
        for i in 0 ..< 16 {
            Thread.sleep(forTimeInterval: 0.06)
            _ = engine.collectOnceSynchronously(includeProcesses: i == 15)
        }
        let frame = engine.currentFrame

        for dark in [true, false] {
            renderPanelPreview(
                settings: settings, frame: frame, section: .overview, showSettings: false,
                adjacent: .device, isDark: dark,
                to: dirURL.appendingPathComponent(dark ? "tabs-dark.png" : "tabs-light.png")
            )
            renderPanelPreview(
                settings: settings, frame: frame, section: .device, showSettings: false, isDark: dark,
                to: dirURL.appendingPathComponent(dark ? "device-dark.png" : "device-light.png")
            )
        }
        renderPanelPreview(
            settings: settings,
            frame: frame,
            section: .overview,
            showSettings: false,
            isDark: true,
            to: dirURL.appendingPathComponent("v12_nothing_home_dark.png")
        )
        renderPanelPreview(
            settings: settings,
            frame: frame,
            section: .overview,
            showSettings: false,
            isDark: false,
            to: dirURL.appendingPathComponent("v12_nothing_home_light.png")
        )
        renderPanelPreview(
            settings: settings,
            frame: frame,
            section: .processes,
            showSettings: false,
            isDark: true,
            to: dirURL.appendingPathComponent("v12_nothing_processes_dark.png")
        )
        renderPanelPreview(
            settings: settings,
            frame: frame,
            section: .details,
            showSettings: false,
            isDark: true,
            to: dirURL.appendingPathComponent("v12_nothing_wave_dark.png")
        )
        renderPanelPreview(
            settings: settings,
            frame: frame,
            section: .overview,
            showSettings: true,
            isDark: true,
            to: dirURL.appendingPathComponent("v12_nothing_settings_dark.png")
        )
        renderPanelPreview(
            settings: settings,
            frame: frame,
            section: .overview,
            showSettings: true,
            isDark: false,
            to: dirURL.appendingPathComponent("v12_nothing_settings_light.png")
        )

        renderStatusBarShowcase(settings: settings, frame: frame, to: dirURL.appendingPathComponent("v12_statusbar_styles.png"))
        print("Rendered v12 Nothing-OS Pure-AppKit previews to \(outputDir)")
    }

    @MainActor
    private static func renderInstallerPreviewSnapshots(to outputDir: String) {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)

        let dirURL = URL(fileURLWithPath: outputDir, isDirectory: true)
        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)

        let suite = UserDefaults(suiteName: "com.bio.installer.preview.\(UUID().uuidString)") ?? .standard
        let settings = AppSettings(defaults: suite)
        settings.hasCompletedOnboarding = false
        let engine = TelemetryEngine(settings: settings)

        _ = engine.collectOnceSynchronously(includeProcesses: false)
        for _ in 0 ..< 8 {
            Thread.sleep(forTimeInterval: 0.05)
            _ = engine.collectOnceSynchronously(includeProcesses: false)
        }
        let frame = engine.currentFrame

        renderPanelPreview(
            settings: settings,
            frame: frame,
            section: .overview,
            showSettings: false,
            showOnboarding: true,
            isDark: true,
            to: dirURL.appendingPathComponent("bio_onboarding_dark.png")
        )
        renderPanelPreview(
            settings: settings,
            frame: frame,
            section: .overview,
            showSettings: false,
            showOnboarding: true,
            isDark: false,
            to: dirURL.appendingPathComponent("bio_onboarding_light.png")
        )
        InstallLocationGuard.renderOfflinePreview(
            isDark: true,
            to: dirURL.appendingPathComponent("bio_move_guard_dark.png")
        )
        InstallLocationGuard.renderOfflinePreview(
            isDark: false,
            to: dirURL.appendingPathComponent("bio_move_guard_light.png")
        )
        print("Rendered Bio installer & onboarding native AppKit previews to \(outputDir)")
    }

    @MainActor
    private static func renderPanelPreview(
        settings: AppSettings,
        frame: TelemetryFrame,
        section: InspectSection,
        showSettings: Bool,
        showOnboarding: Bool = false,
        adjacent: InspectSection? = nil,
        isDark: Bool,
        to url: URL
    ) {
        let contentSize = DashboardCanvasView.canvasSize
        let pad: CGFloat = 22
        let sections = [section, adjacent].compactMap { $0 }
        let totalW = Int((contentSize.width + pad) * CGFloat(sections.count) + pad)
        let totalH = Int(contentSize.height + pad * 2)

        let root = HUDRootContainerView(settings: settings)
        root.frame = NSRect(origin: .zero, size: contentSize)
        root.setOfflineDarkOverride(isDark)
        root.setShowSettings(showSettings, notify: false)
        root.setShowOnboarding(showOnboarding)
        root.update(frameData: frame)
        root.dashboardView.detailDeck.maskIPForPreview = true

        // Composite onto soft Liquid Glass preview backdrop
        guard let outRep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: totalW * 2,
            pixelsHigh: totalH * 2,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return }
        outRep.size = NSSize(width: totalW, height: totalH)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: outRep)
        let ctx = NSGraphicsContext.current!.cgContext
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!

        // Nothing OS architectural dotted backdrop
        let bgColors: [CGColor] = isDark
            ? [NSColor(hex: 0x090A0C).cgColor, NSColor(hex: 0x101216).cgColor, NSColor(hex: 0x0A0B0E).cgColor]
            : [NSColor(hex: 0xE2E4E8).cgColor, NSColor(hex: 0xECEDF0).cgColor, NSColor(hex: 0xDFE1E6).cgColor]
        if let grad = CGGradient(colorsSpace: cs, colors: bgColors as CFArray, locations: [0, 0.5, 1]) {
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: 0, y: CGFloat(totalH)),
                end: CGPoint(x: CGFloat(totalW), y: 0),
                options: []
            )
        }
        // Subtle architectural dot grid on preview wallpaper
        ctx.setFillColor((isDark ? NSColor(white: 1.0, alpha: 0.08) : NSColor(hex: 0x111214, alpha: 0.09)).cgColor)
        for gx in stride(from: 9.0, to: Double(totalW), by: 16.0) {
            for gy in stride(from: 9.0, to: Double(totalH), by: 16.0) {
                ctx.fillEllipse(in: CGRect(x: gx - 0.6, y: gy - 0.6, width: 1.2, height: 1.2))
            }
        }

        for (column, selected) in sections.enumerated() {
            root.setSection(selected, notify: false)
            if !showSettings && !showOnboarding {
                root.dashboardView.detailDeck.devices.loadPreview()
            }
            root.repaintAll(immediate: true)
            root.layoutSubtreeIfNeeded()
            let x = pad + CGFloat(column) * (pad + contentSize.width)
            // Translucent unified Liquid Glass sheet (24pt rounded, zero outer gray bezel)
            let sheetRect = CGRect(x: x, y: pad, width: contentSize.width, height: contentSize.height)
            ctx.saveGState()
            ctx.addPath(CGPath(roundedRect: sheetRect, cornerWidth: 24, cornerHeight: 24, transform: nil))
            ctx.clip()

            let glassColors: [CGColor] = isDark
                ? [NSColor(hex: 0x131519, alpha: 0.90).cgColor, NSColor(hex: 0x0C0D10, alpha: 0.94).cgColor]
                : [NSColor(hex: 0xF7F7F9, alpha: 0.86).cgColor, NSColor(hex: 0xECEEF2, alpha: 0.90).cgColor]
            if let glassGrad = CGGradient(colorsSpace: cs, colors: glassColors as CFArray, locations: [0, 1]) {
                ctx.drawLinearGradient(
                    glassGrad,
                    start: CGPoint(x: sheetRect.minX, y: sheetRect.maxY),
                    end: CGPoint(x: sheetRect.maxX, y: sheetRect.minY),
                    options: []
                )
            }

            // Paint the exact CPURenderedView tree in flipped coordinates directly onto the sheet!
            ctx.saveGState()
            ctx.translateBy(x: sheetRect.minX, y: sheetRect.maxY)
            ctx.scaleBy(x: 1.0, y: -1.0)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            if showOnboarding {
                root.onboardingView.compositeTree(into: ctx)
            } else if showSettings {
                root.settingsView.compositeTree(into: ctx)
            } else {
                root.dashboardView.compositeTree(into: ctx)
            }
            NSGraphicsContext.restoreGraphicsState()
            ctx.restoreGState()

            ctx.restoreGState()
        }
        NSGraphicsContext.restoreGraphicsState()

        if let png = outRep.representation(using: .png, properties: [:]) {
            try? png.write(to: url)
        }
    }

    @MainActor
    private static func renderStatusBarShowcase(settings: AppSettings, frame: TelemetryFrame, to url: URL) {
        let sbRenderer = StatusBarHUDRenderer()
        let canvasW = 500
        let canvasH = 224
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: canvasW * 2,
            pixelsHigh: canvasH * 2,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return }
        rep.size = NSSize(width: canvasW, height: canvasH)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let ctx = NSGraphicsContext.current!.cgContext

        ctx.setFillColor(NSColor(srgbRed: 0.09, green: 0.10, blue: 0.12, alpha: 1).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: canvasW, height: canvasH))

        let styles: [(StatusBarStyle, String)] = [
            (.bearIcon, "\(StatusBarStyle.bearIcon.displayName) (default)"),
            (.monoWave, StatusBarStyle.monoWave.displayName),
            (.minimalText, StatusBarStyle.minimalText.displayName),
            (.compactStack, StatusBarStyle.compactStack.displayName)
        ]

        for (i, pair) in styles.enumerated() {
            settings.statusBarStyle = pair.0
            let y = CGFloat(canvasH - 42 - i * 48)

            let darkRect = CGRect(x: 14, y: y, width: 228, height: 26)
            ctx.setFillColor(NSColor(srgbRed: 0.14, green: 0.15, blue: 0.18, alpha: 1).cgColor)
            ctx.addPath(CGPath(roundedRect: darkRect, cornerWidth: 7, cornerHeight: 7, transform: nil))
            ctx.fillPath()

            let darkImg = sbRenderer.render(
                snapshot: frame.snapshot,
                cpuHistory: frame.cpuHistory,
                settings: settings,
                isDarkMenuBar: true,
                asTemplate: false
            ).image
            darkImg.draw(in: NSRect(x: 24, y: y + 2, width: darkImg.size.width, height: darkImg.size.height))

            let lightRect = CGRect(x: 258, y: y, width: 228, height: 26)
            ctx.setFillColor(NSColor(srgbRed: 0.92, green: 0.93, blue: 0.95, alpha: 1).cgColor)
            ctx.addPath(CGPath(roundedRect: lightRect, cornerWidth: 7, cornerHeight: 7, transform: nil))
            ctx.fillPath()

            let lightImg = sbRenderer.render(
                snapshot: frame.snapshot,
                cpuHistory: frame.cpuHistory,
                settings: settings,
                isDarkMenuBar: false,
                asTemplate: false
            ).image
            lightImg.draw(in: NSRect(x: 268, y: y + 2, width: lightImg.size.width, height: lightImg.size.height))

            let attrs: [NSAttributedString.Key: Any] = [
                .font: HUDFontCache.rounded(size: 10, weight: .medium),
                .foregroundColor: NSColor(white: 0.72, alpha: 1)
            ]
            (pair.1 as NSString).draw(at: CGPoint(x: 16, y: y + 28), withAttributes: attrs)
        }

        NSGraphicsContext.restoreGraphicsState()
        if let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: url)
        }
    }

    private static func runDiagnosticSnapshot() {
        let cpu = CPUCollector()
        let mem = MemoryCollector()
        let gpu = GPUCollector()
        let net = NetworkCollector()
        let disk = DiskCollector()
        let power = PowerThermalCollector()

        _ = cpu.sample()
        _ = net.sample()
        _ = disk.sample()
        Thread.sleep(forTimeInterval: 0.25)

        let c = cpu.sample()
        let m = mem.sample()
        let g = gpu.sample()
        let n = net.sample()
        let d = disk.sample()
        let p = power.sample()

        print("=== Bio Diagnostic ===")
        print("Chip   : \(c.modelName) (\(c.topologySummary))")
        print("CPU    : \(TelemetryFormatter.formatPercent(c.totalUsage, decimals: 1))")
        print("Memory : \(TelemetryFormatter.formatMemoryBytes(m.usedBytes)) / \(TelemetryFormatter.formatMemoryBytes(m.totalBytes)) (\(TelemetryFormatter.formatPercent(m.usagePercent, decimals: 1)))")
        if g.isAvailable {
            print("GPU    : \(g.modelName) \(TelemetryFormatter.formatPercent(g.deviceUtilization))")
        }
        print("Net    : \(n.primaryInterface) ↓\(TelemetryFormatter.formatSpeed(n.downloadBytesPerSec)) ↑\(TelemetryFormatter.formatSpeed(n.uploadBytesPerSec))")
        print("Disk   : \(d.volumeName) \(TelemetryFormatter.formatStorageBytes(d.availableBytes)) free")
        print("Uptime : \(TelemetryFormatter.formatUptime(p.uptimeSeconds))")
    }
}
