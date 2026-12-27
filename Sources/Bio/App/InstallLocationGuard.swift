import AppKit
import CoreGraphics
import Foundation
import BioCore
import QuartzCore

/// Pure-AppKit Liquid Glass guard modal presented ONLY when the user launches `Bio.app`
/// directly from a mounted DMG (`/Volumes/...`) or macOS App Translocation instead of `/Applications`.
@MainActor
final class InstallLocationGuard {
    static let contentSize = NSSize(width: 380, height: 214)
    private static let stageInsets = NSEdgeInsets(top: 12, left: 12, bottom: 14, right: 12)

    private var panel: NSPanel?
    private var canvasView: MoveGuardCanvasView?
    private var keyMonitor: Any?
    private var isMoving = false

    static func shouldPromptForCurrentBundle() -> Bool {
        InstallLocationPolicy.shouldOfferMoveToApplications(bundlePath: Bundle.main.bundlePath)
    }

    func present(settings: AppSettings, onContinueWithoutMoving: @escaping @MainActor () -> Void) {
        let panelSize = NSSize(
            width: Self.contentSize.width + Self.stageInsets.left + Self.stageInsets.right,
            height: Self.contentSize.height + Self.stageInsets.top + Self.stageInsets.bottom
        )
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let origin = NSPoint(
            x: screenFrame.midX - panelSize.width * 0.5,
            y: screenFrame.midY - panelSize.height * 0.5 + 32
        )

        let modal = MoveGuardPanel(origin: origin, size: panelSize)
        switch settings.appearanceMode {
        case .system: modal.appearance = nil
        case .light: modal.appearance = NSAppearance(named: .aqua)
        case .dark: modal.appearance = NSAppearance(named: .darkAqua)
        }

        let isDark = resolveDarkMode(settings: settings)
        let colors = HUDPalette.palette(for: settings.theme).colors(isDark: isDark)

        let stage = MoveGuardStageView(frame: NSRect(origin: .zero, size: panelSize), insets: Self.stageInsets)
        let canvas = MoveGuardCanvasView(
            sourcePath: Bundle.main.bundlePath,
            colors: colors
        )
        stage.configure(hostedView: canvas, isDark: isDark)
        modal.contentView = stage

        canvas.onLater = { [weak self] in
            self?.dismiss()
            onContinueWithoutMoving()
        }
        canvas.onMoveNow = { [weak self] in
            self?.performMoveToApplications()
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if event.keyCode == 53 { // ESC
                Task { @MainActor in
                    guard let self, !self.isMoving else { return }
                    self.dismiss()
                    onContinueWithoutMoving()
                }
                return nil
            }
            return event
        }

        self.panel = modal
        self.canvasView = canvas

        NSApp.activate(ignoringOtherApps: true)
        modal.makeKeyAndOrderFront(nil)
        canvas.renderTreeNow()
    }

    func dismiss() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        panel?.orderOut(nil)
        panel = nil
        canvasView = nil
    }

    private func performMoveToApplications() {
        guard !isMoving else { return }
        isMoving = true
        canvasView?.setBusyState(statusText: "Copying Bio to Applications…")

        let sourceURL = Bundle.main.bundleURL
        Task.detached(priority: .userInitiated) {
            let result = Self.copyBundleToApplications(sourceURL: sourceURL)
            await MainActor.run { [weak self] in
                guard let self else { return }
                switch result {
                case .success(let destURL):
                    self.canvasView?.setBusyState(statusText: "Reopening Bio from Applications…")
                    let config = NSWorkspace.OpenConfiguration()
                    config.createsNewApplicationInstance = true
                    NSWorkspace.shared.openApplication(at: destURL, configuration: config) { _, error in
                        Task { @MainActor in
                            if error != nil {
                                self.isMoving = false
                                self.canvasView?.setErrorState("Bio was copied. Open it from Applications.")
                            } else {
                                NSApp.terminate(nil)
                            }
                        }
                    }
                case .failure(let error):
                    self.isMoving = false
                    self.canvasView?.setErrorState("Drag Bio to Applications manually (error \((error as NSError).code).")
                }
            }
        }
    }

    private nonisolated static func copyBundleToApplications(sourceURL: URL) -> Result<URL, Error> {
        let fm = FileManager.default
        let appName = sourceURL.lastPathComponent.hasSuffix(".app") ? sourceURL.lastPathComponent : "Bio.app"

        // Prefer `/Applications/Bio.app`; gracefully fall back to `~/Applications/Bio.app` if `/Applications` is non-writable.
        let systemApps = URL(fileURLWithPath: "/Applications", isDirectory: true)
        let userApps = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)

        let targetDir: URL
        if fm.isWritableFile(atPath: systemApps.path) {
            targetDir = systemApps
        } else {
            do {
                try fm.createDirectory(at: userApps, withIntermediateDirectories: true)
                targetDir = userApps
            } catch {
                return .failure(error)
            }
        }

        let destURL = targetDir.appendingPathComponent(appName, isDirectory: true)
        let stagingURL = targetDir.appendingPathComponent(".\(appName).staging.\(UUID().uuidString)", isDirectory: true)

        do {
            try fm.copyItem(at: sourceURL, to: stagingURL)

            if fm.fileExists(atPath: destURL.path) {
                do {
                    try fm.trashItem(at: destURL, resultingItemURL: nil)
                } catch {
                    try fm.removeItem(at: destURL)
                }
            }
            try fm.moveItem(at: stagingURL, to: destURL)

            // Best-effort clear quarantine flag on newly copied bundle
            let xattr = Process()
            xattr.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
            xattr.arguments = ["-dr", "com.apple.quarantine", destURL.path]
            try? xattr.run()
            xattr.waitUntilExit()

            return .success(destURL)
        } catch {
            try? fm.removeItem(at: stagingURL)
            return .failure(error)
        }
    }

    private func resolveDarkMode(settings: AppSettings) -> Bool {
        switch settings.appearanceMode {
        case .light: return false
        case .dark: return true
        case .system:
            if let style = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleInterfaceStyle"] as? String,
               style.caseInsensitiveCompare("Dark") == .orderedSame
            {
                return true
            }
            return NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        }
    }

    // MARK: - Offline Preview Renderer

    static func renderOfflinePreview(isDark: Bool, to url: URL) {
        let colors = HUDPalette.palette(for: .pureGlass).colors(isDark: isDark)
        let canvas = MoveGuardCanvasView(sourcePath: "/Volumes/Bio/Bio.app", colors: colors)
        canvas.renderTreeNow()

        let pad: CGFloat = 24
        let totalW = Int(contentSize.width + pad * 2)
        let totalH = Int(contentSize.height + pad * 2)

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

        let bgColors: [CGColor] = isDark
            ? [NSColor(hex: 0x090A0C).cgColor, NSColor(hex: 0x101216).cgColor, NSColor(hex: 0x0A0B0E).cgColor]
            : [NSColor(hex: 0xE2E4E8).cgColor, NSColor(hex: 0xECEDF0).cgColor, NSColor(hex: 0xDFE1E6).cgColor]
        if let grad = CGGradient(colorsSpace: cs, colors: bgColors as CFArray, locations: [0, 0.5, 1]) {
            ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: CGFloat(totalH)), end: CGPoint(x: CGFloat(totalW), y: 0), options: [])
        }
        ctx.setFillColor((isDark ? NSColor(white: 1.0, alpha: 0.08) : NSColor(hex: 0x111214, alpha: 0.09)).cgColor)
        for gx in stride(from: 9.0, to: Double(totalW), by: 16.0) {
            for gy in stride(from: 9.0, to: Double(totalH), by: 16.0) {
                ctx.fillEllipse(in: CGRect(x: gx - 0.6, y: gy - 0.6, width: 1.2, height: 1.2))
            }
        }

        let sheetRect = CGRect(x: pad, y: pad, width: contentSize.width, height: contentSize.height)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 22, color: NSColor(white: 0, alpha: isDark ? 0.55 : 0.22).cgColor)
        ctx.setFillColor((isDark ? NSColor(hex: 0x0F1115) : NSColor(hex: 0xF5F6F8)).cgColor)
        ctx.addPath(CGPath(roundedRect: sheetRect, cornerWidth: 24, cornerHeight: 24, transform: nil))
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: sheetRect, cornerWidth: 24, cornerHeight: 24, transform: nil))
        ctx.clip()

        let glassColors: [CGColor] = isDark
            ? [NSColor(hex: 0x14161B, alpha: 0.94).cgColor, NSColor(hex: 0x0C0E12, alpha: 0.97).cgColor]
            : [NSColor(hex: 0xF8F9FB, alpha: 0.92).cgColor, NSColor(hex: 0xECEEF2, alpha: 0.95).cgColor]
        if let glassGrad = CGGradient(colorsSpace: cs, colors: glassColors as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(glassGrad, start: CGPoint(x: sheetRect.minX, y: sheetRect.maxY), end: CGPoint(x: sheetRect.maxX, y: sheetRect.minY), options: [])
        }

        ctx.saveGState()
        ctx.translateBy(x: sheetRect.minX, y: sheetRect.maxY)
        ctx.scaleBy(x: 1.0, y: -1.0)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        canvas.compositeTree(into: ctx)
        NSGraphicsContext.restoreGraphicsState()
        ctx.restoreGState()

        ctx.restoreGState()
        NSGraphicsContext.restoreGraphicsState()

        if let png = outRep.representation(using: .png, properties: [:]) {
            try? png.write(to: url)
        }
    }
}

// MARK: - Borderless Liquid Glass Modal Panel & Stage

private final class MoveGuardPanel: NSPanel {
    init(origin: NSPoint, size: NSSize) {
        super.init(
            contentRect: NSRect(origin: origin, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        self.isFloatingPanel = true
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.isMovableByWindowBackground = false
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private final class MoveGuardStageView: NSView {
    private let insets: NSEdgeInsets
    private let clipView = NSView()
    private let smokedTintView = NSView()
    private var glassView: NSView?
    private var hostedView: NSView?

    init(frame frameRect: NSRect, insets: NSEdgeInsets) {
        self.insets = insets
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        clipView.wantsLayer = true
        clipView.layer?.backgroundColor = NSColor.clear.cgColor
        clipView.layer?.cornerRadius = 24
        clipView.layer?.cornerCurve = .continuous
        clipView.layer?.masksToBounds = true
        addSubview(clipView)

        smokedTintView.wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func configure(hostedView: NSView, isDark: Bool) {
        let glassLayerView: NSView
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(frame: .zero)
            glass.style = .regular
            glass.cornerRadius = 0
            glass.tintColor = nil
            glass.wantsLayer = true
            glassLayerView = glass
        } else {
            let effect = NSVisualEffectView(frame: .zero)
            effect.material = .hudWindow
            effect.blendingMode = .behindWindow
            effect.state = .active
            effect.wantsLayer = true
            glassLayerView = effect
        }

        let tint = isDark
            ? NSColor(hex: 0x0B0C0F, alpha: 0.84)
            : NSColor(hex: 0xF5F6F8, alpha: 0.62)
        smokedTintView.layer?.backgroundColor = tint.cgColor

        self.glassView = glassLayerView
        self.hostedView = hostedView
        clipView.addSubview(glassLayerView)
        clipView.addSubview(smokedTintView)
        clipView.addSubview(hostedView)
        applyExactFrames()
    }

    override func layout() {
        super.layout()
        applyExactFrames()
    }

    private func applyExactFrames() {
        let visibleRect = NSRect(
            x: insets.left,
            y: insets.bottom,
            width: max(1, bounds.width - insets.left - insets.right),
            height: max(1, bounds.height - insets.top - insets.bottom)
        )
        clipView.frame = visibleRect
        glassView?.frame = clipView.bounds.insetBy(dx: -2, dy: -2)
        smokedTintView.frame = clipView.bounds
        hostedView?.frame = clipView.bounds
    }
}

// MARK: - Pure CPU-Rendered Move Guard Canvas

final class MoveGuardCanvasView: CPURenderedView {
    var onLater: (() -> Void)?
    var onMoveNow: (() -> Void)?

    private let sourcePath: String
    private let colors: HUDResolvedColors
    private var statusMessage: String?
    private var isErrorStatus = false
    private var isBusy = false

    let laterButton = TactilePillButton(frame: CGRect(x: 18, y: 162, width: 112, height: 34))
    let moveButton = TactilePillButton(frame: CGRect(x: 138, y: 162, width: 224, height: 34))

    init(sourcePath: String, colors: HUDResolvedColors) {
        self.sourcePath = sourcePath
        self.colors = colors
        super.init(frame: CGRect(origin: .zero, size: InstallLocationGuard.contentSize))
        setupControls()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    private func setupControls() {
        laterButton.title = "Not Now"
        laterButton.fontSize = 11.2
        laterButton.isCapsule = false
        laterButton.cornerRadius = 11.0
        laterButton.colors = colors
        laterButton.customFill = colors.subtleFill
        laterButton.customTextColor = colors.secondaryInk
        laterButton.setAccessibilityIdentifier("moveGuardLaterButton")
        laterButton.onClick = { [weak self] in
            guard let self, !self.isBusy else { return }
            self.onLater?()
        }
        addSubview(laterButton)

        moveButton.title = "Move and Relaunch  →"
        moveButton.fontSize = 11.5
        moveButton.isCapsule = false
        moveButton.cornerRadius = 11.0
        moveButton.isSelected = true
        moveButton.colors = colors
        moveButton.customFill = colors.signal
        moveButton.customTextColor = NSColor.white
        moveButton.setAccessibilityIdentifier("moveGuardConfirmButton")
        moveButton.onClick = { [weak self] in
            guard let self, !self.isBusy else { return }
            self.onMoveNow?()
        }
        addSubview(moveButton)
    }

    func setBusyState(statusText: String) {
        isBusy = true
        isErrorStatus = false
        statusMessage = statusText
        moveButton.title = "Moving…"
        moveButton.customFill = colors.signal.withAlphaComponent(0.60)
        invalidateCanvas()
    }

    func setErrorState(_ message: String) {
        isBusy = false
        isErrorStatus = true
        statusMessage = message
        moveButton.title = "Try Again  →"
        moveButton.customFill = colors.signal
        invalidateCanvas()
    }

    override func render(in ctx: CGContext) {
        let c = colors

        // Subtle inner rim card border
        let outerInset = bounds.insetBy(dx: 0.5, dy: 0.5)
        ctx.setStrokeColor(c.tileBorder.cgColor)
        ctx.setLineWidth(0.8)
        ctx.addPath(CGPath(roundedRect: outerInset, cornerWidth: 23.5, cornerHeight: 23.5, transform: nil))
        ctx.strokePath()

        // Existing Bio S3-B App Logo
        let logoRect = CGRect(x: 16, y: 18, width: 64, height: 64)
        BioBrandIconLoader.drawInFlippedContext(ctx, rect: logoRect)

        // Header eyebrow + title + body
        HUDChartDrawer.fillCircle(ctx, center: CGPoint(x: 92.5, y: 26.5), radius: 2.5, color: c.signal)
        HUDChartDrawer.drawText(
            "MOUNTED VOLUME DETECTED",
            at: CGPoint(x: 99, y: 20.5),
            font: HUDFontCache.mono(size: 8.8, weight: .bold),
            color: c.signal
        )
        HUDChartDrawer.drawText(
            "Move Bio to Applications?",
            at: CGPoint(x: 90, y: 36.5),
            font: HUDFontCache.rounded(size: 15.0, weight: .bold),
            color: c.primaryInk,
            maxWidth: 274
        )
        HUDChartDrawer.drawText(
            "Move Bio so you can safely eject the disk image.",
            at: CGPoint(x: 90, y: 61.0),
            font: HUDFontCache.rounded(size: 10.2, weight: .regular),
            color: c.secondaryInk,
            maxWidth: 274
        )
        HUDChartDrawer.drawText(
            "You can then turn on Launch at Login in Settings.",
            at: CGPoint(x: 90, y: 76.5),
            font: HUDFontCache.rounded(size: 10.2, weight: .regular),
            color: c.secondaryInk,
            maxWidth: 274
        )

        HUDChartDrawer.drawDashedDivider(ctx, y: 104.5, minX: 18, maxX: 362, color: c.divider)

        // Path / status telemetry strip
        let pathStrip = CGRect(x: 18, y: 116, width: 344, height: 32)
        HUDChartDrawer.fillNothingTile(ctx, rect: pathStrip, radius: 10, colors: c)

        let displayStatus: String
        let statusColor: NSColor
        if let msg = statusMessage {
            displayStatus = msg
            statusColor = isErrorStatus ? c.alert : c.primaryInk
        } else {
            let shortSource = abbreviatedPath(sourcePath)
            displayStatus = "\(shortSource)   →   /Applications/Bio.app"
            statusColor = c.secondaryInk
        }

        HUDChartDrawer.fillCircle(
            ctx,
            center: CGPoint(x: pathStrip.minX + 12, y: pathStrip.midY),
            radius: 2.2,
            color: isErrorStatus ? c.alert : c.signal
        )
        HUDChartDrawer.drawText(
            displayStatus,
            at: CGPoint(x: pathStrip.minX + 21, y: pathStrip.minY + 9.5),
            font: statusMessage == nil
                ? HUDFontCache.mono(size: 9.1, weight: .medium)
                : HUDFontCache.rounded(size: 9.8, weight: .medium),
            color: statusColor,
            maxWidth: pathStrip.width - 30
        )
    }

    private func abbreviatedPath(_ path: String) -> String {
        if path.contains("/AppTranslocation/") {
            return "AppTranslocation/.../Bio.app"
        }
        return path
    }
}
