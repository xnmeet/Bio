import AppKit
import BioCore
import QuartzCore

/// 40 radial ticks with one major division per 10%. Animate with the compositor
/// only when the same visible volume has a new reading.
final class StorageDialView: CPURenderedView {
    private let ink = CAShapeLayer()
    private let sweep = CAShapeLayer()
    private let cursor = CAShapeLayer()
    private var colors: HUDResolvedColors?
    private var volume: String?
    private var value: Double = 0
    private let center = CGPoint(x: 20, y: 20)
    private let dial = CALayer()

    init(x: CGFloat) {
        super.init(frame: CGRect(x: x, y: 27.5, width: 40, height: 40))
        isHidden = true
        let ticks = CGMutablePath()
        for i in 0..<40 {
            let angle = CGFloat(i) * .pi / 20
            let radius: CGFloat = i.isMultiple(of: 4) ? 14.35 : 16
            ticks.move(to: CGPoint(x: 20 + sin(angle) * radius, y: 20 - cos(angle) * radius))
            ticks.addLine(to: CGPoint(x: 20 + sin(angle) * 19, y: 20 - cos(angle) * 19))
        }
        dial.frame = bounds
        dial.contentsScale = 2
        for shape in [ink, sweep, cursor] {
            shape.frame = bounds
            shape.contentsScale = 2
            shape.fillColor = nil
            shape.lineCap = .round
        }
        ink.lineWidth = 1.35
        ink.path = ticks
        let circle = CGMutablePath()
        circle.addArc(center: center, radius: 17, startAngle: -.pi / 2, endAngle: .pi * 1.5, clockwise: false)
        sweep.path = circle
        sweep.lineWidth = 9
        sweep.lineCap = .butt
        sweep.strokeColor = NSColor.black.cgColor
        ink.mask = sweep
        let tip = CGMutablePath()
        tip.move(to: CGPoint(x: 20, y: 1.1))
        tip.addLine(to: CGPoint(x: 20, y: 6.2))
        cursor.path = tip
        cursor.lineWidth = 2.1
        dial.addSublayer(ink)
        dial.addSublayer(cursor)
        layer?.addSublayer(dial)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func stop() {
        sweep.removeAllAnimations()
        cursor.removeAllAnimations()
        volume = nil
    }

    func show(_ drive: StorageSpace, colors: HUDResolvedColors, animated: Bool) {
        let percent = min(100, max(0, drive.percentUsed))
        let sameStyle = self.colors?.styleSignature == colors.styleSignature
        let sameDrive = volume == drive.id && !isHidden
        let moved = percent.rounded() != value.rounded()
        guard !sameDrive || !sameStyle || moved || abs(percent - value) >= 0.25 else { return }
        let animate = animated && sameDrive && sameStyle && moved
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let old = value / 100
        let new = percent / 100
        value = percent
        self.colors = colors
        isHidden = false
        volume = drive.id
        setAccessibilityLabel("\(drive.name), \(Int(percent.rounded())) percent used")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sweep.removeAllAnimations()
        cursor.removeAllAnimations()
        ink.strokeColor = colors.primaryInk.cgColor
        sweep.strokeEnd = new
        cursor.strokeColor = colors.signal.cgColor
        cursor.setValue(new * 2 * Double.pi, forKeyPath: "transform.rotation.z")
        cursor.isHidden = new == 0
        if animate {
            func interpolate(_ layer: CALayer, _ key: String, scale: Double) {
                let move = CABasicAnimation(keyPath: key)
                move.fromValue = old * scale
                move.toValue = new * scale
                move.duration = 0.38
                move.timingFunction = CAMediaTimingFunction(controlPoints: 0.24, 0.64, 0.32, 1)
                layer.add(move, forKey: "usage")
            }
            interpolate(sweep, "strokeEnd", scale: 1)
            interpolate(cursor, "transform.rotation.z", scale: 2 * .pi)
        }
        CATransaction.commit()
        invalidateCanvas()
    }

    override func render(in ctx: CGContext) {
        guard let c = colors, let ticks = ink.path else { return }
        ctx.saveGState()
        ctx.setLineWidth(1.13)
        ctx.setLineCap(.round)
        ctx.setStrokeColor(c.softInk.withAlphaComponent(c.isDark ? 0.21 : 0.18).cgColor)
        ctx.addPath(ticks)
        ctx.strokePath()
        ctx.restoreGState()
        let label = "\(Int(value.rounded()))%"
        let font = HUDFontCache.mono(size: label.count == 4 ? 8.8 : 10.4, weight: .semibold)
        let size = HUDChartDrawer.measureText(label, font: font)
        HUDChartDrawer.drawText(label, at: CGPoint(x: 20 - size.width / 2, y: 19.5 - size.height / 2),
                                font: font, color: c.primaryInk)
    }

    override func compositeTree(into ctx: CGContext) {
        guard !isHidden else { return }
        super.compositeTree(into: ctx)
        dial.render(in: ctx)
    }
}
