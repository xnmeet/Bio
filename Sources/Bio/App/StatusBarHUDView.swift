import AppKit
import CoreText
import BioCore

struct StatusBarHitZone: Sendable {
    let minX: CGFloat
    let maxX: CGFloat
    let section: InspectSection
}

struct StatusBarRenderResult {
    let image: NSImage
    let hitZones: [StatusBarHitZone]
}

/// Renders strictly monochrome, hairline-precision menu bar telemetry with SF Pro Rounded tabular digits
/// and an optional minimalist live-mood polar bear silhouette.
@MainActor
final class StatusBarHUDRenderer {
    private let barHeight: CGFloat = 22.0
    private var fontCache: [String: NSFont] = [:]
    private var lastSignature: String?
    private var lastResult: StatusBarRenderResult?

    func render(
        snapshot: SystemSnapshot,
        cpuHistory: [Double],
        settings: AppSettings,
        isDarkMenuBar: Bool,
        asTemplate: Bool = true
    ) -> StatusBarRenderResult {
        let style = settings.statusBarStyle
        let mood = BearMoodState.evaluate(from: snapshot, alertThreshold: settings.highLoadAlertThreshold)

        // Skip redundant menu bar bitmap redraws when rendered content is identical.
        if asTemplate {
            let sig = makeSignature(snapshot: snapshot, cpuHistory: cpuHistory, settings: settings, mood: mood)
            if sig == lastSignature, let cached = lastResult {
                return cached
            }
            let result = drawStatusBar(
                snapshot: snapshot,
                cpuHistory: cpuHistory,
                settings: settings,
                style: style,
                mood: mood,
                isDarkMenuBar: isDarkMenuBar,
                asTemplate: asTemplate
            )
            lastSignature = sig
            lastResult = result
            return result
        }

        return drawStatusBar(
            snapshot: snapshot,
            cpuHistory: cpuHistory,
            settings: settings,
            style: style,
            mood: mood,
            isDarkMenuBar: isDarkMenuBar,
            asTemplate: asTemplate
        )
    }

    private func makeSignature(
        snapshot: SystemSnapshot,
        cpuHistory: [Double],
        settings: AppSettings,
        mood: BearMoodState
    ) -> String {
        let stacked = settings.statusBarStyle == .compactStack
        let showsCPU = stacked || settings.showCPUInStatusBar
            || (!settings.showMemoryInStatusBar && !settings.showGPUInStatusBar && !settings.showNetworkInStatusBar)
        let cpuInt = showsCPU ? Int(min(100, snapshot.cpu.totalUsage).rounded()) : -1
        let memInt = stacked || settings.showMemoryInStatusBar ? Int(min(100, snapshot.memory.usagePercent).rounded()) : -1
        let gpuInt = settings.showGPUInStatusBar && snapshot.gpu.isAvailable
            ? Int(min(100, snapshot.gpu.deviceUtilization).rounded()) : -1
        let icon = settings.statusBarStyle == .bearIcon ? mood.rawValue : ""
        let netSig = settings.showNetworkInStatusBar
            ? "\(TelemetryFormatter.formatCompactSpeed(snapshot.network.downloadBytesPerSec))/\(TelemetryFormatter.formatCompactSpeed(snapshot.network.uploadBytesPerSec))"
            : ""
        let waveSig: String
        if settings.statusBarStyle == .monoWave {
            waveSig = cpuHistory.suffix(16).map { String(Int(($0 / 4.0).rounded())) }.joined(separator: ",")
        } else {
            waveSig = ""
        }
        return "\(settings.statusBarStyle.rawValue)|\(settings.showCPUInStatusBar)|\(settings.showMemoryInStatusBar)|\(settings.showGPUInStatusBar)|\(settings.showNetworkInStatusBar)|\(cpuInt)|\(memInt)|\(gpuInt)|\(icon)|\(netSig)|\(waveSig)"
    }

    private func drawStatusBar(
        snapshot: SystemSnapshot,
        cpuHistory: [Double],
        settings: AppSettings,
        style: StatusBarStyle,
        mood: BearMoodState,
        isDarkMenuBar: Bool,
        asTemplate: Bool
    ) -> StatusBarRenderResult {
        let layout = computeLayout(snapshot: snapshot, settings: settings, style: style)

        let size = NSSize(width: ceil(layout.width), height: barHeight)
        let baseInk: NSColor = asTemplate
            ? NSColor.black
            : (isDarkMenuBar ? NSColor.white : NSColor(white: 0.08, alpha: 1.0))

        let image = NSImage(size: size, flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setShouldAntialias(true)
            ctx.setAllowsAntialiasing(true)

            switch style {
            case .monoWave:
                self.drawMonoWave(
                    ctx: ctx,
                    snapshot: snapshot,
                    cpuHistory: cpuHistory,
                    settings: settings,
                    ink: baseInk
                )
            case .bearIcon:
                self.drawBearIconStyle(
                    ctx: ctx,
                    snapshot: snapshot,
                    mood: mood,
                    settings: settings,
                    ink: baseInk
                )
            case .minimalText:
                self.drawMinimalText(
                    ctx: ctx,
                    snapshot: snapshot,
                    settings: settings,
                    ink: baseInk
                )
            case .compactStack:
                self.drawCompactStack(
                    snapshot: snapshot,
                    settings: settings,
                    ink: baseInk
                )
            }
            return true
        }
        image.isTemplate = asTemplate
        return StatusBarRenderResult(image: image, hitZones: layout.zones)
    }

    // MARK: - Dynamic Layout & Hit Zones

    private func computeLayout(
        snapshot: SystemSnapshot,
        settings: AppSettings,
        style: StatusBarStyle
    ) -> (width: CGFloat, zones: [StatusBarHitZone]) {
        let showCPU = settings.showCPUInStatusBar || (!settings.showMemoryInStatusBar && !settings.showGPUInStatusBar && !settings.showNetworkInStatusBar)
        let showMem = settings.showMemoryInStatusBar
        let showGPU = settings.showGPUInStatusBar && snapshot.gpu.isAvailable
        let showNet = settings.showNetworkInStatusBar

        var x: CGFloat = 4
        var zones: [StatusBarHitZone] = []

        switch style {
        case .monoWave:
            let cpuW: CGFloat = 28 + (showCPU ? 31 : 0)
            zones.append(.init(minX: x, maxX: x + cpuW, section: .overview))
            x += cpuW
            if showMem {
                zones.append(.init(minX: x, maxX: x + 36, section: .details))
                x += 36
            }
            if showGPU {
                zones.append(.init(minX: x, maxX: x + 36, section: .overview))
                x += 36
            }
            if showNet {
                zones.append(.init(minX: x, maxX: x + 44, section: .overview))
                x += 44
            }
            return (x + 2, zones)

        case .bearIcon:
            let cpuW: CGFloat = 21 + (showCPU ? 31 : 0)
            zones.append(.init(minX: x, maxX: x + cpuW, section: .overview))
            x += cpuW
            if showMem {
                zones.append(.init(minX: x, maxX: x + 36, section: .details))
                x += 36
            }
            if showGPU {
                zones.append(.init(minX: x, maxX: x + 36, section: .overview))
                x += 36
            }
            if showNet {
                zones.append(.init(minX: x, maxX: x + 44, section: .overview))
                x += 44
            }
            return (x + 2, zones)

        case .minimalText:
            if showCPU {
                zones.append(.init(minX: x, maxX: x + 30, section: .overview))
                x += 30
            }
            if showMem {
                let extra: CGFloat = showCPU ? 36 : 30
                zones.append(.init(minX: x, maxX: x + extra, section: .details))
                x += extra
            }
            if showGPU {
                zones.append(.init(minX: x, maxX: x + 36, section: .overview))
                x += 36
            }
            if showNet {
                zones.append(.init(minX: x, maxX: x + 44, section: .overview))
                x += 44
            }
            return (x + 2, zones)

        case .compactStack:
            if showCPU || showMem {
                zones.append(.init(minX: x, maxX: x + 48, section: .overview))
                x += 48
            }
            if showGPU {
                zones.append(.init(minX: x, maxX: x + 44, section: .overview))
                x += 44
            }
            if showNet {
                zones.append(.init(minX: x, maxX: x + 44, section: .overview))
                x += 44
            }
            return (x + 2, zones)
        }
    }

    // MARK: - Mode 1: Hairline Monochrome Waveform + Percentages (Default)

    private func drawMonoWave(
        ctx: CGContext,
        snapshot: SystemSnapshot,
        cpuHistory: [Double],
        settings: AppSettings,
        ink: NSColor
    ) {
        var x: CGFloat = 4
        let waveRect = CGRect(x: x, y: 5.0, width: 23.0, height: 12.0)
        drawHairlineSparkline(in: waveRect, samples: Array(cpuHistory.suffix(16)), ink: ink, ctx: ctx)
        x += 28

        drawTrailingNumbers(x: x, ctx: ctx, snapshot: snapshot, settings: settings, ink: ink)
    }

    // MARK: - Mode 2: Minimalist Polar Bear Mood Icon + Percentages

    private func drawBearIconStyle(
        ctx: CGContext,
        snapshot: SystemSnapshot,
        mood: BearMoodState,
        settings: AppSettings,
        ink: NSColor
    ) {
        var x: CGFloat = 4
        drawMinimalBearHead(in: CGRect(x: x, y: 3.5, width: 16.5, height: 15.0), mood: mood, ink: ink, ctx: ctx)
        x += 21

        drawTrailingNumbers(x: x, ctx: ctx, snapshot: snapshot, settings: settings, ink: ink)
    }

    private func drawTrailingNumbers(
        x startX: CGFloat,
        ctx: CGContext,
        snapshot: SystemSnapshot,
        settings: AppSettings,
        ink: NSColor
    ) {
        var x = startX
        let showCPU = settings.showCPUInStatusBar || (!settings.showMemoryInStatusBar && !settings.showGPUInStatusBar && !settings.showNetworkInStatusBar)

        if showCPU {
            drawRoundedText(
                String(format: "%.0f%%", min(100, snapshot.cpu.totalUsage)),
                at: CGPoint(x: x, y: 4.5),
                size: 11.2,
                weight: .medium,
                color: ink.withAlphaComponent(0.95)
            )
            x += 31
        }

        if settings.showMemoryInStatusBar {
            drawHairlineSeparator(atX: x - 3.5, ink: ink, ctx: ctx)
            drawRoundedText(
                String(format: "%.0f%%", min(100, snapshot.memory.usagePercent)),
                at: CGPoint(x: x + 3.0, y: 4.5),
                size: 11.2,
                weight: .regular,
                color: ink.withAlphaComponent(0.62)
            )
            x += 36
        }

        if settings.showGPUInStatusBar && snapshot.gpu.isAvailable {
            drawHairlineSeparator(atX: x - 3.5, ink: ink, ctx: ctx)
            drawRoundedText(
                String(format: "%.0f%%", min(100, snapshot.gpu.deviceUtilization)),
                at: CGPoint(x: x + 3.0, y: 4.5),
                size: 11.0,
                weight: .regular,
                color: ink.withAlphaComponent(0.55)
            )
            x += 36
        }

        if settings.showNetworkInStatusBar {
            drawNetStack(
                x: x + 1,
                down: snapshot.network.downloadBytesPerSec,
                up: snapshot.network.uploadBytesPerSec,
                ink: ink
            )
        }
    }

    // MARK: - Mode 3: Minimal Typography Only

    private func drawMinimalText(
        ctx: CGContext,
        snapshot: SystemSnapshot,
        settings: AppSettings,
        ink: NSColor
    ) {
        var x: CGFloat = 4
        let showCPU = settings.showCPUInStatusBar || (!settings.showMemoryInStatusBar && !settings.showGPUInStatusBar && !settings.showNetworkInStatusBar)
        var drawnPrevious = false

        if showCPU {
            drawRoundedText(
                String(format: "%.0f%%", min(100, snapshot.cpu.totalUsage)),
                at: CGPoint(x: x, y: 4.5),
                size: 11.4,
                weight: .medium,
                color: ink.withAlphaComponent(0.95)
            )
            x += 30
            drawnPrevious = true
        }

        if settings.showMemoryInStatusBar {
            if drawnPrevious {
                drawHairlineSeparator(atX: x - 3.0, ink: ink, ctx: ctx)
                x += 5
            }
            drawRoundedText(
                String(format: "%.0f%%", min(100, snapshot.memory.usagePercent)),
                at: CGPoint(x: x, y: 4.5),
                size: 11.4,
                weight: .regular,
                color: ink.withAlphaComponent(0.60)
            )
            x += 31
            drawnPrevious = true
        }

        if settings.showGPUInStatusBar && snapshot.gpu.isAvailable {
            if drawnPrevious {
                drawHairlineSeparator(atX: x - 3.0, ink: ink, ctx: ctx)
                x += 5
            }
            drawRoundedText(
                String(format: "%.0f%%", min(100, snapshot.gpu.deviceUtilization)),
                at: CGPoint(x: x, y: 4.5),
                size: 11.0,
                weight: .regular,
                color: ink.withAlphaComponent(0.52)
            )
            x += 31
        }

        if settings.showNetworkInStatusBar {
            drawNetStack(
                x: x + 1,
                down: snapshot.network.downloadBytesPerSec,
                up: snapshot.network.uploadBytesPerSec,
                ink: ink
            )
        }
    }

    // MARK: - Mode 4: Compact Two-Line Monochrome Stack

    private func drawCompactStack(
        snapshot: SystemSnapshot,
        settings: AppSettings,
        ink: NSColor
    ) {
        var x: CGFloat = 4
        let showCPU = settings.showCPUInStatusBar || !settings.showMemoryInStatusBar

        if showCPU || settings.showMemoryInStatusBar {
            drawRoundedText("CPU", at: CGPoint(x: x, y: 11.4), size: 7.2, weight: .medium, color: ink.withAlphaComponent(0.50))
            drawRoundedText(
                String(format: "%2.0f%%", min(100, snapshot.cpu.totalUsage)),
                at: CGPoint(x: x + 20.5, y: 11.1),
                size: 8.6,
                weight: .semibold,
                color: ink.withAlphaComponent(0.94)
            )

            drawRoundedText("RAM", at: CGPoint(x: x, y: 2.0), size: 7.2, weight: .medium, color: ink.withAlphaComponent(0.50))
            drawRoundedText(
                String(format: "%2.0f%%", min(100, snapshot.memory.usagePercent)),
                at: CGPoint(x: x + 20.5, y: 1.7),
                size: 8.6,
                weight: .medium,
                color: ink.withAlphaComponent(0.68)
            )
            x += 48
        }

        if settings.showGPUInStatusBar && snapshot.gpu.isAvailable {
            drawRoundedText("GPU", at: CGPoint(x: x, y: 11.4), size: 7.2, weight: .medium, color: ink.withAlphaComponent(0.50))
            drawRoundedText(
                String(format: "%2.0f%%", min(100, snapshot.gpu.deviceUtilization)),
                at: CGPoint(x: x, y: 2.0),
                size: 8.6,
                weight: .medium,
                color: ink.withAlphaComponent(0.75)
            )
            x += 44
        }

        if settings.showNetworkInStatusBar {
            drawNetStack(
                x: x + 1,
                down: snapshot.network.downloadBytesPerSec,
                up: snapshot.network.uploadBytesPerSec,
                ink: ink
            )
        }
    }

    // MARK: - Minimalist Vector Primitives

    private static func circleIntersections(_ c1: CGPoint, _ r1: CGFloat, _ c2: CGPoint, _ r2: CGFloat) -> [CGPoint] {
        let dx = c2.x - c1.x
        let dy = c2.y - c1.y
        let d = hypot(dx, dy)
        guard d > 1e-5, d <= r1 + r2 + 1e-5, d >= abs(r1 - r2) - 1e-5 else { return [] }
        let a = (r1 * r1 - r2 * r2 + d * d) / (2 * d)
        let h = sqrt(max(0, r1 * r1 - a * a))
        let mx = c1.x + a * dx / d
        let my = c1.y + a * dy / d
        let rx = -dy * (h / d)
        let ry =  dx * (h / d)
        return [CGPoint(x: mx + rx, y: my + ry), CGPoint(x: mx - rx, y: my - ry)]
    }

    private static func angle(_ from: CGPoint, _ to: CGPoint) -> CGFloat {
        atan2(to.y - from.y, to.x - from.x)
    }

    /// Homologous Bio S3-B Swiss Negative-Space Polar Bear Mark for the macOS Menu Bar.
    private func drawMinimalBearHead(in rect: CGRect, mood: BearMoodState, ink: NSColor, ctx: CGContext) {
        let w = min(rect.width, rect.height) * 1.18
        let cx = rect.midX
        let bodyC = CGPoint(x: cx, y: rect.midY - w * 0.03)
        let R = w * 0.360

        let earAng: CGFloat = 46.0 * .pi / 180.0
        let earD = w * 0.335
        let rEar = w * 0.112
        let rEarC = CGPoint(x: bodyC.x + cos(earAng) * earD, y: bodyC.y + sin(earAng) * earD)
        let lEarC = CGPoint(x: bodyC.x - cos(earAng) * earD, y: bodyC.y + sin(earAng) * earD)

        let fInR = w * 0.034
        let fOutR = w * 0.028
        guard let rFilletIn = Self.circleIntersections(bodyC, R + fInR, rEarC, rEar + fInR).sorted(by: { $0.y > $1.y }).first,
              let rFilletOut = Self.circleIntersections(bodyC, R + fOutR, rEarC, rEar + fOutR).sorted(by: { $0.y < $1.y }).first
        else { return }

        let dotC = CGPoint(x: cx, y: bodyC.y - w * 0.252)
        let cradleR = w * 0.152
        let tipR = w * 0.040
        let dotR = w * 0.094
        guard let rTipC = Self.circleIntersections(bodyC, R - tipR, dotC, cradleR + tipR).sorted(by: { $0.x > $1.x }).first else {
            return
        }
        let lTipC = CGPoint(x: 2 * cx - rTipC.x, y: rTipC.y)
        let lFilletIn  = CGPoint(x: 2 * cx - rFilletIn.x,  y: rFilletIn.y)
        let lFilletOut = CGPoint(x: 2 * cx - rFilletOut.x, y: rFilletOut.y)

        let bearPath = CGMutablePath()
        bearPath.addArc(center: bodyC, radius: R, startAngle: Self.angle(bodyC, lFilletIn), endAngle: Self.angle(bodyC, rFilletIn), clockwise: true)
        bearPath.addArc(center: rFilletIn, radius: fInR, startAngle: Self.angle(rFilletIn, bodyC), endAngle: Self.angle(rFilletIn, rEarC), clockwise: false)
        bearPath.addArc(center: rEarC, radius: rEar, startAngle: Self.angle(rEarC, rFilletIn), endAngle: Self.angle(rEarC, rFilletOut), clockwise: true)
        bearPath.addArc(center: rFilletOut, radius: fOutR, startAngle: Self.angle(rFilletOut, rEarC), endAngle: Self.angle(rFilletOut, bodyC), clockwise: false)
        bearPath.addArc(center: bodyC, radius: R, startAngle: Self.angle(bodyC, rFilletOut), endAngle: Self.angle(bodyC, rTipC), clockwise: true)
        bearPath.addArc(center: rTipC, radius: tipR, startAngle: Self.angle(bodyC, rTipC), endAngle: Self.angle(rTipC, dotC), clockwise: true)
        bearPath.addArc(center: dotC, radius: cradleR, startAngle: Self.angle(dotC, rTipC), endAngle: Self.angle(dotC, lTipC), clockwise: false)
        bearPath.addArc(center: lTipC, radius: tipR, startAngle: Self.angle(lTipC, dotC), endAngle: Self.angle(bodyC, lTipC), clockwise: true)
        bearPath.addArc(center: bodyC, radius: R, startAngle: Self.angle(bodyC, lTipC), endAngle: Self.angle(bodyC, lFilletOut), clockwise: true)
        bearPath.addArc(center: lFilletOut, radius: fOutR, startAngle: Self.angle(lFilletOut, bodyC), endAngle: Self.angle(lFilletOut, lEarC), clockwise: false)
        bearPath.addArc(center: lEarC, radius: rEar, startAngle: Self.angle(lEarC, lFilletOut), endAngle: Self.angle(lEarC, lFilletIn), clockwise: true)
        bearPath.addArc(center: lFilletIn, radius: fInR, startAngle: Self.angle(lFilletIn, lEarC), endAngle: Self.angle(lFilletIn, bodyC), clockwise: false)
        bearPath.closeSubpath()

        // Solid S3-B bear silhouette + lower Bio core dot
        ctx.setFillColor(ink.withAlphaComponent(0.95).cgColor)
        ctx.addPath(bearPath)
        ctx.fillPath()
        ctx.fillEllipse(in: CGRect(x: dotC.x - dotR, y: dotC.y - dotR, width: dotR * 2, height: dotR * 2))

        // Crisp negative-space facial features punched through via `.clear` blend mode
        ctx.saveGState()
        ctx.setBlendMode(.clear)
        ctx.setStrokeColor(NSColor.black.cgColor)
        ctx.setFillColor(NSColor.black.cgColor)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        let eyeY = bodyC.y + w * 0.115
        let eyeDx = w * 0.145

        // Tiny crisp oval nose
        let noseW = w * 0.105
        let noseH = w * 0.072
        ctx.fillEllipse(in: CGRect(x: cx - noseW * 0.5, y: bodyC.y + w * 0.025 - noseH * 0.5, width: noseW, height: noseH))

        switch mood {
        case .chill:
            ctx.setLineWidth(1.15)
            let span = w * 0.056
            let arch = w * 0.044
            for sign in [-1.0, 1.0] as [CGFloat] {
                let ex = cx + sign * eyeDx
                ctx.beginPath()
                ctx.move(to: CGPoint(x: ex - span, y: eyeY - arch * 0.2))
                ctx.addQuadCurve(to: CGPoint(x: ex + span, y: eyeY - arch * 0.2), control: CGPoint(x: ex, y: eyeY + arch * 1.25))
                ctx.strokePath()
            }
        case .working:
            let er = w * 0.052
            ctx.fillEllipse(in: CGRect(x: cx - eyeDx - er, y: eyeY - er, width: er * 2, height: er * 2))
            ctx.fillEllipse(in: CGRect(x: cx + eyeDx - er, y: eyeY - er, width: er * 2, height: er * 2))
        case .busy:
            let er = w * 0.048
            ctx.fillEllipse(in: CGRect(x: cx - eyeDx - er, y: eyeY - er - 0.3, width: er * 2, height: er * 2))
            ctx.fillEllipse(in: CGRect(x: cx + eyeDx - er, y: eyeY - er - 0.3, width: er * 2, height: er * 2))
            ctx.setLineWidth(1.0)
            ctx.move(to: CGPoint(x: cx - eyeDx - 1.2, y: eyeY + 1.5))
            ctx.addLine(to: CGPoint(x: cx - eyeDx + 1.0, y: eyeY + 0.85))
            ctx.move(to: CGPoint(x: cx + eyeDx + 1.2, y: eyeY + 1.5))
            ctx.addLine(to: CGPoint(x: cx + eyeDx - 1.0, y: eyeY + 0.85))
            ctx.strokePath()
        case .overheated:
            ctx.setLineWidth(1.05)
            ctx.move(to: CGPoint(x: cx - eyeDx - 1.0, y: eyeY + 0.85))
            ctx.addLine(to: CGPoint(x: cx - eyeDx + 0.7, y: eyeY + 0.1))
            ctx.addLine(to: CGPoint(x: cx - eyeDx - 1.0, y: eyeY - 0.65))
            ctx.move(to: CGPoint(x: cx + eyeDx + 1.0, y: eyeY + 0.85))
            ctx.addLine(to: CGPoint(x: cx + eyeDx - 0.7, y: eyeY + 0.1))
            ctx.addLine(to: CGPoint(x: cx + eyeDx + 1.0, y: eyeY - 0.65))
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    private func drawHairlineSparkline(
        in rect: CGRect,
        samples: [Double],
        ink: NSColor,
        ctx: CGContext
    ) {
        ctx.setStrokeColor(ink.withAlphaComponent(0.16).cgColor)
        ctx.setLineWidth(0.5)
        ctx.move(to: CGPoint(x: rect.minX, y: rect.minY))
        ctx.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        ctx.strokePath()

        let series = samples.count >= 2 ? samples : [10.0, 14.0, 12.0, 16.0]
        let stepX = rect.width / CGFloat(max(1, series.count - 1))

        var pts: [CGPoint] = []
        pts.reserveCapacity(series.count)
        for (i, val) in series.enumerated() {
            let norm = CGFloat(min(1.0, max(0.06, val / 100.0)))
            pts.append(CGPoint(x: rect.minX + CGFloat(i) * stepX, y: rect.minY + norm * rect.height))
        }

        let curve = CGMutablePath()
        curve.move(to: pts[0])
        for i in 1 ..< pts.count {
            let prev = pts[i - 1]
            let curr = pts[i]
            let midX = (prev.x + curr.x) * 0.5
            curve.addCurve(to: curr, control1: CGPoint(x: midX, y: prev.y), control2: CGPoint(x: midX, y: curr.y))
        }

        let fillPath = curve.mutableCopy()!
        fillPath.addLine(to: CGPoint(x: pts.last?.x ?? rect.maxX, y: rect.minY))
        fillPath.addLine(to: CGPoint(x: pts.first?.x ?? rect.minX, y: rect.minY))
        fillPath.closeSubpath()

        ctx.saveGState()
        ctx.addPath(fillPath)
        ctx.clip()
        let cs = CGColorSpaceCreateDeviceRGB()
        if let grad = CGGradient(
            colorsSpace: cs,
            colors: [ink.withAlphaComponent(0.18).cgColor, ink.withAlphaComponent(0.0).cgColor] as CFArray,
            locations: [0.0, 1.0]
        ) {
            ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: rect.maxY), end: CGPoint(x: 0, y: rect.minY), options: [])
        }
        ctx.restoreGState()

        ctx.addPath(curve)
        ctx.setStrokeColor(ink.withAlphaComponent(0.90).cgColor)
        ctx.setLineWidth(1.15)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.strokePath()

        if let last = pts.last {
            ctx.setFillColor(ink.withAlphaComponent(0.96).cgColor)
            ctx.fillEllipse(in: CGRect(x: last.x - 1.15, y: last.y - 1.15, width: 2.3, height: 2.3))
        }
    }

    private func drawHairlineSeparator(atX x: CGFloat, ink: NSColor, ctx: CGContext) {
        ctx.setStrokeColor(ink.withAlphaComponent(0.22).cgColor)
        ctx.setLineWidth(0.6)
        ctx.move(to: CGPoint(x: x, y: 6.5))
        ctx.addLine(to: CGPoint(x: x, y: 15.5))
        ctx.strokePath()
    }

    private func drawNetStack(x: CGFloat, down: Double, up: Double, ink: NSColor) {
        drawRoundedText("↓ \(TelemetryFormatter.formatCompactSpeed(down))", at: CGPoint(x: x, y: 11.2), size: 8.0, weight: .medium, color: ink.withAlphaComponent(0.88))
        drawRoundedText("↑ \(TelemetryFormatter.formatCompactSpeed(up))", at: CGPoint(x: x, y: 2.0), size: 8.0, weight: .regular, color: ink.withAlphaComponent(0.55))
    }

    private func roundedTabularFont(size: CGFloat, weight: NSFont.Weight) -> NSFont {
        let key = "\(size)_\(weight.rawValue)"
        if let cached = fontCache[key] {
            return cached
        }
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        let rounded = base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor
        let tabular = rounded.addingAttributes([
            .featureSettings: [
                [
                    NSFontDescriptor.FeatureKey.typeIdentifier: kNumberSpacingType,
                    NSFontDescriptor.FeatureKey.selectorIdentifier: kMonospacedNumbersSelector
                ]
            ]
        ])
        let font = NSFont(descriptor: tabular, size: size) ?? base
        fontCache[key] = font
        return font
    }

    private func drawRoundedText(
        _ string: String,
        at point: CGPoint,
        size: CGFloat,
        weight: NSFont.Weight,
        color: NSColor
    ) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: roundedTabularFont(size: size, weight: weight),
            .foregroundColor: color
        ]
        (string as NSString).draw(at: point, withAttributes: attrs)
    }
}
