import AppKit
import CoreGraphics
import BioCore
import QuartzCore

/// Pure CPU-rasterized layer-backed `NSView` that renders into an sRGB 2× Retina `CGContext`
/// and assigns `layer?.contents = cgImage`, intentionally NEVER overriding `NSView.draw(_:)`.
/// Avoids macOS 27 `CA::CG::AccelRenderer`'s 188 MB Metal shader archive, keeping steady-state RAM ~50 MB & < 0.5% CPU.
class CPURenderedView: NSView {
    private static let sharedColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    override var isFlipped: Bool { true }
    var hasOwnDrawing: Bool { true }

    private var needsRender = false
    private var lastRenderedSize: CGSize = .zero

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.contentsScale = 2.0
        layer?.contentsGravity = .resize
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override func layout() {
        super.layout()
        if bounds.size != lastRenderedSize && bounds.width >= 1 && bounds.height >= 1 {
            invalidateCanvas()
        }
    }

    func invalidateCanvas() {
        guard !needsRender else { return }
        needsRender = true
        DispatchQueue.main.async { [weak self] in
            self?.renderCanvasIfNeeded()
        }
    }

    func renderCanvasIfNeeded() {
        guard needsRender else { return }
        needsRender = false
        renderCanvasNow()
    }

    func renderCanvasNow() {
        needsRender = false
        guard hasOwnDrawing, !isHidden, bounds.width >= 1, bounds.height >= 1 else { return }
        lastRenderedSize = bounds.size

        autoreleasepool {
            let scale: CGFloat = 2.0
            let pxW = max(2, Int((bounds.width * scale).rounded()))
            let pxH = max(2, Int((bounds.height * scale).rounded()))

            guard let ctx = CGContext(
                data: nil,
                width: pxW,
                height: pxH,
                bitsPerComponent: 8,
                bytesPerRow: pxW * 4,
                space: Self.sharedColorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                return
            }

            ctx.setShouldAntialias(true)
            ctx.setAllowsAntialiasing(true)
            ctx.translateBy(x: 0, y: CGFloat(pxH))
            ctx.scaleBy(x: scale, y: -scale)

            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            render(in: ctx)
            NSGraphicsContext.restoreGraphicsState()

            if let cg = ctx.makeImage() {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer?.contents = cg
                CATransaction.commit()
            }
        }
    }

    func releaseBackingBitmapsRecursively() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.contents = nil
        CATransaction.commit()
        for sub in subviews {
            (sub as? CPURenderedView)?.releaseBackingBitmapsRecursively()
        }
    }

    func renderTreeNow() {
        guard !isHidden else { return }
        if hasOwnDrawing {
            renderCanvasNow()
        }
        for sub in subviews where !sub.isHidden {
            (sub as? CPURenderedView)?.renderTreeNow()
        }
    }

    func render(in ctx: CGContext) {}

    func compositeTree(into ctx: CGContext) {
        guard !isHidden else { return }
        ctx.saveGState()
        if hasOwnDrawing {
            render(in: ctx)
        }
        for sub in subviews where !sub.isHidden {
            ctx.saveGState()
            ctx.translateBy(x: sub.frame.minX, y: sub.frame.minY)
            if let cpuSub = sub as? CPURenderedView {
                cpuSub.compositeTree(into: ctx)
            } else if let sprite = sub as? BearCutoutSpriteView {
                sprite.drawForComposite(in: ctx)
            } else if let spatial = sub as? MetalSpatialKumaView {
                spatial.drawSnapshot(in: ctx)
            }
            ctx.restoreGState()
        }
        ctx.restoreGState()
    }
}

/// First-click-guaranteed AppKit control base for `.nonactivatingPanel`.
class FirstClickControlView: CPURenderedView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    var onClick: (() -> Void)?
    var isHovered: Bool = false {
        didSet {
            if isHovered != oldValue { invalidateCanvas() }
        }
    }
    var isPressed: Bool = false {
        didSet {
            if isPressed != oldValue { invalidateCanvas() }
        }
    }

    private var trackingArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea { removeTrackingArea(existing) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false; isPressed = false }
    override func mouseDown(with event: NSEvent) { isPressed = true }

    override func mouseUp(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        let inside = bounds.contains(pt)
        isPressed = false
        if inside { onClick?() }
    }
}

// MARK: - Circular Architectural Icon Button (Pin, Settings, Close)

final class TactileCircleButton: FirstClickControlView {
    var glyph: C1GlyphKind = .sliders { didSet { invalidateCanvas() } }
    var isActive: Bool = false { didSet { invalidateCanvas() } }
    var activeTint: NSColor = .systemRed { didSet { invalidateCanvas() } }
    var colors: HUDResolvedColors? { didSet { invalidateCanvas() } }

    override func render(in ctx: CGContext) {
        guard let c = colors else { return }
        let r = min(bounds.width, bounds.height) * 0.5
        let fill: NSColor
        if isActive {
            fill = activeTint.withAlphaComponent(c.isDark ? 0.22 : 0.14)
        } else if isPressed {
            fill = c.hoverFill
        } else if isHovered {
            fill = c.tileFill.blended(withFraction: 0.12, of: c.primaryInk) ?? c.tileFill
        } else {
            fill = c.tileFill
        }
        HUDChartDrawer.fillNothingTile(ctx, rect: bounds, radius: r, colors: c, fillOverride: fill)

        let iconSize: CGFloat = 13.0
        let iconRect = CGRect(
            x: bounds.midX - iconSize * 0.5,
            y: bounds.midY - iconSize * 0.5,
            width: iconSize,
            height: iconSize
        )
        let ink = isActive ? activeTint : c.controlIconInk
        C1IconRenderer.draw(glyph, in: ctx, rect: iconRect, lineWidth: 1.25, ink: ink, accent: activeTint)
    }
}

// MARK: - Nothing OS Pill / Option Button

final class TactilePillButton: FirstClickControlView {
    var title: String = "" { didSet { if title != oldValue { invalidateCanvas() } } }
    var isSelected: Bool = false { didSet { if isSelected != oldValue { invalidateCanvas() } } }
    var isCapsule: Bool = true { didSet { invalidateCanvas() } }
    var cornerRadius: CGFloat = 9.0 { didSet { invalidateCanvas() } }
    var fontSize: CGFloat = 10.0 { didSet { invalidateCanvas() } }
    var useMonoFont: Bool = false { didSet { invalidateCanvas() } }
    var showSelectedRedDot: Bool = false { didSet { invalidateCanvas() } }
    var invertWhenSelected: Bool = true { didSet { invalidateCanvas() } }
    var accentTint: NSColor = .systemRed { didSet { invalidateCanvas() } }
    var swatchColors: [NSColor] = [] { didSet { invalidateCanvas() } }
    var customFill: NSColor? { didSet { invalidateCanvas() } }
    var customTextColor: NSColor? { didSet { invalidateCanvas() } }
    var colors: HUDResolvedColors? { didSet { invalidateCanvas() } }

    override func render(in ctx: CGContext) {
        guard let c = colors else { return }

        let bg: NSColor
        if let customFill {
            bg = isPressed ? customFill.withAlphaComponent(min(1.0, customFill.alphaComponent + 0.08)) : customFill
        } else if isSelected {
            bg = invertWhenSelected ? c.softInk : accentTint.withAlphaComponent(c.isDark ? 0.22 : 0.14)
        } else if isPressed || isHovered {
            bg = c.hoverFill
        } else {
            bg = c.subtleFill
        }

        if isCapsule {
            HUDChartDrawer.fillCapsule(ctx, rect: bounds, color: bg)
        } else {
            HUDChartDrawer.fillRoundedRect(ctx, rect: bounds, radius: cornerRadius, color: bg)
        }

        let font = useMonoFont
            ? HUDFontCache.mono(size: fontSize, weight: isSelected ? .bold : .medium)
            : HUDFontCache.rounded(size: fontSize, weight: isSelected ? .semibold : .medium, tabular: true)

        let textColor: NSColor
        if let customTextColor {
            textColor = customTextColor
        } else if isSelected {
            textColor = invertWhenSelected ? c.softInkInverse : c.primaryInk
        } else {
            textColor = c.secondaryInk
        }

        let textSize = HUDChartDrawer.measureText(title, font: font)
        if !swatchColors.isEmpty {
            let dotD: CGFloat = 5.5
            let step: CGFloat = 7.0
            let swatchW = dotD + CGFloat(max(0, swatchColors.count - 1)) * step
            let gap: CGFloat = 4.5
            let totalW = swatchW + gap + textSize.width
            let startX = (bounds.width - totalW) * 0.5
            for (idx, sc) in swatchColors.enumerated() {
                HUDChartDrawer.fillCircle(
                    ctx,
                    center: CGPoint(x: startX + dotD * 0.5 + CGFloat(idx) * step, y: bounds.midY),
                    radius: dotD * 0.5,
                    color: sc
                )
            }
            HUDChartDrawer.drawText(
                title,
                at: CGPoint(x: startX + swatchW + gap, y: (bounds.height - textSize.height) * 0.5 - 0.5),
                font: font,
                color: textColor
            )
        } else if isSelected && showSelectedRedDot {
            let dotD: CGFloat = 4.5
            let gap: CGFloat = 4.5
            let totalW = dotD + gap + textSize.width
            let startX = (bounds.width - totalW) * 0.5
            HUDChartDrawer.fillCircle(ctx, center: CGPoint(x: startX + dotD * 0.5, y: bounds.midY), radius: dotD * 0.5, color: accentTint)
            HUDChartDrawer.drawText(
                title,
                at: CGPoint(x: startX + dotD + gap, y: (bounds.height - textSize.height) * 0.5 - 0.5),
                font: font,
                color: textColor
            )
        } else {
            HUDChartDrawer.drawText(
                title,
                at: CGPoint(x: (bounds.width - textSize.width) * 0.5, y: (bounds.height - textSize.height) * 0.5 - 0.5),
                font: font,
                color: textColor
            )
        }
    }
}

// MARK: - Nothing OS Capsule Toggle Switch

final class CapsuleSwitchView: FirstClickControlView {
    var isOn: Bool = false {
        didSet {
            if isOn != oldValue {
                updateThumbPosition(animated: true)
                invalidateCanvas()
            }
        }
    }
    var accentTint: NSColor = .systemRed { didSet { invalidateCanvas() } }
    var colors: HUDResolvedColors? { didSet { invalidateCanvas() } }

    private let thumbLayer = CALayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        thumbLayer.backgroundColor = NSColor.white.cgColor
        thumbLayer.cornerRadius = 6.5
        thumbLayer.borderWidth = 0.5
        thumbLayer.borderColor = NSColor(white: 0.0, alpha: 0.12).cgColor
        layer?.addSublayer(thumbLayer)
        updateThumbPosition(animated: false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override func layout() {
        super.layout()
        updateThumbPosition(animated: false)
    }

    private func updateThumbPosition(animated: Bool) {
        let targetX: CGFloat = isOn ? max(2, bounds.width - 15) : 2
        let targetRect = CGRect(x: targetX, y: 2, width: 13, height: 13)
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        CATransaction.setAnimationDuration(0.18)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        thumbLayer.frame = targetRect
        CATransaction.commit()
    }

    override func render(in ctx: CGContext) {
        guard let c = colors else { return }
        let offFill = c.isDark ? NSColor(white: 1.0, alpha: 0.17) : NSColor(hex: 0x111214, alpha: 0.16)
        let fill = isOn ? accentTint : offFill
        HUDChartDrawer.fillCapsule(ctx, rect: bounds, color: fill)

        let targetX: CGFloat = isOn ? max(2, bounds.width - 15) : 2
        let thumbRect = CGRect(x: targetX, y: 2, width: 13, height: 13)
        HUDChartDrawer.fillCircle(ctx, center: CGPoint(x: thumbRect.midX, y: thumbRect.midY), radius: 6.5, color: .white)
    }
}

// MARK: - Nothing 3-Segment Pill Tab Bar (Hardware / Processes / 60s History) with Red Signal Dot

final class SlidingTabBarView: CPURenderedView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    var selectedSection: InspectSection = .overview {
        didSet {
            if selectedSection != oldValue {
                invalidateCanvas()
            }
        }
    }

    var colors: HUDResolvedColors? {
        didSet { invalidateCanvas() }
    }

    var onSelect: ((InspectSection) -> Void)?

    private var hoveredIndex: Int? = nil {
        didSet { if hoveredIndex != oldValue { invalidateCanvas() } }
    }
    private var trackingArea: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityIdentifier("tabBar")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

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

    private func segmentRect(at index: Int) -> CGRect {
        let inset: CGFloat = 2.5
        let gap: CGFloat = 2.5
        let count = InspectSection.allCases.count
        let innerW = bounds.width - inset * 2 - gap * CGFloat(count - 1)
        let segW = innerW / CGFloat(count)
        let x = inset + CGFloat(index) * (segW + gap)
        return CGRect(x: x, y: inset, width: segW, height: bounds.height - inset * 2)
    }

    private func index(at point: CGPoint) -> Int? {
        for i in 0 ..< InspectSection.allCases.count {
            if segmentRect(at: i).contains(point) { return i }
        }
        return nil
    }

    override func mouseMoved(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        hoveredIndex = index(at: pt)
    }

    override func mouseExited(with event: NSEvent) {
        hoveredIndex = nil
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        if let idx = index(at: pt) {
            let section = InspectSection.allCases[idx]
            if section != selectedSection {
                selectedSection = section
                onSelect?(section)
            }
        }
    }

    override func render(in ctx: CGContext) {
        guard let c = colors else { return }
        HUDChartDrawer.fillCapsule(ctx, rect: bounds, color: c.subtleFill)

        let selectedIdx = InspectSection.allCases.firstIndex(of: selectedSection) ?? 0
        let activeRect = segmentRect(at: selectedIdx)
        HUDChartDrawer.fillCapsule(ctx, rect: activeRect, color: c.softInk)

        for (idx, tab) in InspectSection.allCases.enumerated() {
            let r = segmentRect(at: idx)
            let isSel = (tab == selectedSection)
            if !isSel && hoveredIndex == idx {
                HUDChartDrawer.fillCapsule(ctx, rect: r, color: c.hoverFill)
            }

            let font = HUDFontCache.mono(size: 9.8, weight: isSel ? .bold : .medium)
            let txtSize = HUDChartDrawer.measureText(tab.title, font: font)
            if isSel {
                let dotD: CGFloat = 4.5
                let gap: CGFloat = 4.5
                let totalW = dotD + gap + txtSize.width
                let startX = r.midX - totalW * 0.5
                HUDChartDrawer.fillCircle(ctx, center: CGPoint(x: startX + dotD * 0.5, y: r.midY), radius: dotD * 0.5, color: c.signal)
                HUDChartDrawer.drawText(
                    tab.title,
                    at: CGPoint(x: startX + dotD + gap, y: r.midY - txtSize.height * 0.5 - 0.5),
                    font: font,
                    color: c.softInkInverse
                )
            } else {
                HUDChartDrawer.drawText(
                    tab.title,
                    at: CGPoint(x: r.midX - txtSize.width * 0.5, y: r.midY - txtSize.height * 0.5 - 0.5),
                    font: font,
                    color: c.secondaryInk
                )
            }
        }
    }
}

// MARK: - Circular Nothing Glyph LED Medallion + Studio 3D Polar Bear Kuma

final class BearCutoutSpriteView: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private(set) var cgImage: CGImage?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.contentsGravity = .resizeAspect
        layer?.contentsScale = 2.0
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func setCGImage(_ cg: CGImage?) {
        self.cgImage = cg
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.contents = cg
        CATransaction.commit()
    }

    func drawForComposite(in ctx: CGContext) {
        guard let cg = cgImage else { return }
        ctx.saveGState()
        ctx.translateBy(x: 0, y: bounds.height)
        ctx.scaleBy(x: 1.0, y: -1.0)
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: bounds)
        ctx.restoreGState()
    }
}

final class GlyphKumaMedallionView: FirstClickControlView {
    var mood: BearMoodState = .chill {
        didSet {
            if mood != oldValue {
                spatialKumaView.setMood(mood, isDark: colors?.isDark ?? true)
                invalidateCanvas()
            }
        }
    }

    let spatialKumaView = MetalSpatialKumaView()

    private var cpuFraction: Double = 0
    private var gpuFraction: Double = 0
    private var ramFraction: Double = 0
    private var pulseBoost: Double = 0
    private var colors: HUDResolvedColors?
    private var lastDrawSig: String = ""

    private var dragOriginWindow: NSPoint = .zero
    private var didStartDrag: Bool = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        layer?.masksToBounds = false
        addSubview(spatialKumaView)
        setAccessibilityIdentifier("bearMascot")
        toolTip = "Drag to turn Kuma or click to pulse the halo"
        spatialKumaView.setMood(mood, isDark: true)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override func layout() {
        super.layout()
        let stageSize: CGFloat = 86
        spatialKumaView.frame = CGRect(
            x: (bounds.width - stageSize) * 0.5,
            y: (bounds.height - stageSize) * 0.5 + 1.0,
            width: stageSize,
            height: stageSize
        )
    }

    func setInteractiveActive(_ active: Bool) {
        spatialKumaView.setActive(active)
    }

    func updateCursorLook(nx: CGFloat, ny: CGFloat) {
        spatialKumaView.updateCursorLook(nx: nx, ny: ny)
    }

    func resetCursorLook() {
        spatialKumaView.resetCursorLook()
    }

    func update(
        mood: BearMoodState,
        cpuFraction: Double,
        gpuFraction: Double,
        ramFraction: Double,
        colors: HUDResolvedColors
    ) {
        self.mood = mood
        self.cpuFraction = cpuFraction
        self.gpuFraction = gpuFraction
        self.ramFraction = ramFraction
        self.colors = colors
        spatialKumaView.setMood(mood, isDark: colors.isDark)

        let sig = "\(colors.styleSignature)|\(mood.rawValue)|\(Int((cpuFraction * 40).rounded()))|\(Int((gpuFraction * 20).rounded()))|\(Int((ramFraction * 20).rounded()))|\(Int((pulseBoost * 10).rounded()))"
        if sig != lastDrawSig {
            lastDrawSig = sig
            invalidateCanvas()
        }
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        spatialKumaView.setHovered(true)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        spatialKumaView.setHovered(false)
    }

    override func mouseDown(with event: NSEvent) {
        isPressed = true
        dragOriginWindow = event.locationInWindow
        didStartDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        let cur = event.locationInWindow
        let dx = cur.x - dragOriginWindow.x
        // Window coordinates are Y-up; negate dy for flipped top-down shader space!
        let dy = -(cur.y - dragOriginWindow.y)
        if !didStartDrag && hypot(dx, dy) >= 4.0 {
            didStartDrag = true
            spatialKumaView.beginDrag()
        }
        if didStartDrag {
            spatialKumaView.updateDrag(deltaX: dx, deltaY: dy)
        }
    }

    override func mouseUp(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        let inside = bounds.contains(pt)
        isPressed = false
        if didStartDrag {
            didStartDrag = false
            spatialKumaView.endDrag()
            triggerGlyphPulseOnly()
        } else if inside {
            triggerPetAndGlyphPulse()
            onClick?()
        }
    }

    private func triggerPetAndGlyphPulse() {
        spatialKumaView.triggerPoke()
        triggerGlyphPulseOnly()
    }

    /// Crisp discrete 4-step Glyph ring flash (0% idle CPU after 280ms).
    private func triggerGlyphPulseOnly() {
        let steps: [(TimeInterval, Double)] = [(0.0, 1.0), (0.09, 0.62), (0.18, 0.28), (0.28, 0.0)]
        for (delay, val) in steps {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self else { return }
                self.pulseBoost = val
                self.lastDrawSig = ""
                self.invalidateCanvas()
            }
        }
    }

    override func render(in ctx: CGContext) {
        guard let c = colors else { return }
        let r = min(bounds.width, bounds.height) * 0.5
        let fill = isPressed ? c.hoverFill : c.tileFill
        HUDChartDrawer.fillNothingTile(ctx, rect: bounds, radius: r, colors: c, fillOverride: fill)

        // Curved Nothing Glyph LED Halo around the circular widget perimeter
        HUDChartDrawer.drawGlyphHalo(
            in: ctx,
            center: CGPoint(x: bounds.midX, y: bounds.midY),
            radius: r - 5.5,
            cpuFraction: cpuFraction,
            gpuFraction: gpuFraction,
            ramFraction: ramFraction,
            pulseBoost: pulseBoost,
            colors: c
        )
    }
}
