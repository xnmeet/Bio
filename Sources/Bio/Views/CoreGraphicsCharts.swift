import AppKit
import CoreGraphics

/// Pure CoreGraphics Nothing OS 3.0 dot-matrix & hardware instrument drawing primitives.
/// Designed for flipped (`isFlipped == true`) 2× Retina CPU contexts (`CPURenderedView`).
@MainActor
enum HUDChartDrawer {
    // Authentic 5×7 Circular LED Dot-Matrix Glyph Table (Nothing Ndot DNA)
    private static let dotFont: [Character: [String]] = [
        "0": ["01110", "10001", "10011", "10101", "11001", "10001", "01110"],
        "1": ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
        "2": ["01110", "10001", "00001", "00110", "01000", "10000", "11111"],
        "3": ["01110", "10001", "00001", "00110", "00001", "10001", "01110"],
        "4": ["00010", "00110", "01010", "10010", "11111", "00010", "00010"],
        "5": ["11111", "10000", "11110", "00001", "00001", "10001", "01110"],
        "6": ["01110", "10000", "11110", "10001", "10001", "10001", "01110"],
        "7": ["11111", "00001", "00010", "00100", "01000", "01000", "01000"],
        "8": ["01110", "10001", "10001", "01110", "10001", "10001", "01110"],
        "9": ["01110", "10001", "10001", "01111", "00001", "00010", "01100"],
        "%": ["11001", "11010", "00100", "01000", "10110", "00110", "00000"],
        " ": ["00000", "00000", "00000", "00000", "00000", "00000", "00000"]
    ]

    static func fillRoundedRect(_ ctx: CGContext, rect: CGRect, radius: CGFloat, color: NSColor) {
        let r = min(radius, min(rect.width, rect.height) * 0.5)
        ctx.setFillColor(color.cgColor)
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil))
        ctx.fillPath()
    }

    static func fillNothingTile(_ ctx: CGContext, rect: CGRect, radius: CGFloat, colors: HUDResolvedColors, fillOverride: NSColor? = nil) {
        let r = min(radius, min(rect.width, rect.height) * 0.5)
        let path = CGPath(roundedRect: rect.insetBy(dx: 0.4, dy: 0.4), cornerWidth: r, cornerHeight: r, transform: nil)
        ctx.setFillColor((fillOverride ?? colors.tileFill).cgColor)
        ctx.addPath(path)
        ctx.fillPath()

        ctx.setStrokeColor(colors.tileBorder.cgColor)
        ctx.setLineWidth(0.75)
        ctx.addPath(path)
        ctx.strokePath()
    }

    static func fillCapsule(_ ctx: CGContext, rect: CGRect, color: NSColor) {
        fillRoundedRect(ctx, rect: rect, radius: min(rect.width, rect.height) * 0.5, color: color)
    }

    static func fillCircle(_ ctx: CGContext, center: CGPoint, radius: CGFloat, color: NSColor) {
        ctx.setFillColor(color.cgColor)
        ctx.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    static func strokeCircle(_ ctx: CGContext, center: CGPoint, radius: CGFloat, lineWidth: CGFloat, color: NSColor) {
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(lineWidth)
        ctx.strokeEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    static func drawDashedDivider(_ ctx: CGContext, y: CGFloat, minX: CGFloat, maxX: CGFloat, color: NSColor) {
        ctx.saveGState()
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(0.8)
        ctx.setLineDash(phase: 0, lengths: [2.5, 2.5])
        ctx.move(to: CGPoint(x: minX, y: y))
        ctx.addLine(to: CGPoint(x: maxX, y: y))
        ctx.strokePath()
        ctx.restoreGState()
    }

    static func drawText(
        _ string: String,
        at point: CGPoint,
        font: NSFont,
        color: NSColor,
        maxWidth: CGFloat? = nil,
        alignment: NSTextAlignment = .left
    ) {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        style.alignment = alignment
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: style
        ]
        if let maxWidth {
            let rect = CGRect(x: point.x, y: point.y, width: maxWidth, height: font.pointSize * 1.45)
            (string as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: attrs)
        } else {
            (string as NSString).draw(at: point, withAttributes: attrs)
        }
    }

    static func measureText(_ string: String, font: NSFont) -> CGSize {
        (string as NSString).size(withAttributes: [.font: font])
    }

    // MARK: - 1. Genuine 5×7 Circular LED Dot-Matrix Numerals (e.g. "46%" or "100%")

    static func drawDotMatrixText(
        in ctx: CGContext,
        text: String,
        origin: CGPoint,
        dotRadius: CGFloat = 1.95,
        step: CGFloat = 4.75,
        onColor: NSColor,
        percentColor: NSColor,
        offColor: NSColor
    ) {
        let chars = Array(text)
        let charW = 5.0 * step
        let charGap = step * 1.05
        var ox = origin.x

        for ch in chars {
            let grid = dotFont[ch] ?? dotFont[" "]!
            let isPct = (ch == "%")
            for r in 0 ..< 7 {
                let rowStr = grid[r]
                var colIdx = 0
                for bit in rowStr {
                    let on = (bit == "1")
                    let cx = ox + CGFloat(colIdx) * step + dotRadius
                    let cy = origin.y + CGFloat(r) * step + dotRadius
                    let radius = on ? dotRadius : dotRadius * 0.68
                    let col = on ? (isPct ? percentColor : onColor) : offColor
                    fillCircle(ctx, center: CGPoint(x: cx, y: cy), radius: radius, color: col)
                    colIdx += 1
                }
            }
            ox += charW + charGap
        }
    }

    // MARK: - 2. Curved Segmented Nothing Glyph LED Halo around Circular Kuma Medallion

    static func drawGlyphHalo(
        in ctx: CGContext,
        center: CGPoint,
        radius: CGFloat,
        cpuFraction: Double,
        gpuFraction: Double,
        ramFraction: Double,
        pulseBoost: Double,
        colors: HUDResolvedColors
    ) {
        struct Segment {
            let startAngle: CGFloat
            let endAngle: CGFloat
            let fraction: Double
            let isHot: Bool
            let isPrimary: Bool
        }

        // In flipped coords, -pi/2 is 12 o'clock and increasing angle runs clockwise!
        let segments: [Segment] = [
            // Top curved CPU Glyph arc (-148° to -32°)
            Segment(startAngle: -.pi * 0.82, endAngle: -.pi * 0.18, fraction: cpuFraction, isHot: cpuFraction >= 0.82, isPrimary: true),
            // Bottom-left GPU Glyph arc (108° to 168°)
            Segment(startAngle: .pi * 0.60, endAngle: .pi * 0.94, fraction: gpuFraction, isHot: false, isPrimary: false),
            // Bottom-right RAM Glyph arc (12° to 72°)
            Segment(startAngle: .pi * 0.06, endAngle: .pi * 0.40, fraction: ramFraction, isHot: ramFraction >= 0.86, isPrimary: false)
        ]

        ctx.saveGState()
        ctx.setLineCap(.round)
        let lw: CGFloat = 3.5

        for seg in segments {
            // Inactive etched Glyph track
            ctx.setStrokeColor(colors.dotOff.cgColor)
            ctx.setLineWidth(lw)
            ctx.beginPath()
            ctx.addArc(center: center, radius: radius, startAngle: seg.startAngle, endAngle: seg.endAngle, clockwise: false)
            ctx.strokePath()

            // Active illuminated Glyph LED segment
            let span = seg.endAngle - seg.startAngle
            let frac = min(1.0, max(0.08, seg.fraction + pulseBoost * 0.35))
            let activeEnd = seg.startAngle + span * CGFloat(frac)
            let isSignal = seg.isHot || (pulseBoost > 0.15 && seg.isPrimary)
            let col = isSignal ? colors.signal : colors.primaryInk

            if colors.isDark || isSignal || pulseBoost > 0.05 {
                let glowAlpha: CGFloat = isSignal ? 0.34 : (pulseBoost > 0.05 ? CGFloat(0.28 * pulseBoost) : 0.16)
                ctx.setStrokeColor(col.withAlphaComponent(glowAlpha).cgColor)
                ctx.setLineWidth(lw + 3.2)
                ctx.beginPath()
                ctx.addArc(center: center, radius: radius, startAngle: seg.startAngle, endAngle: activeEnd, clockwise: false)
                ctx.strokePath()
            }

            ctx.setStrokeColor(col.cgColor)
            ctx.setLineWidth(lw)
            ctx.beginPath()
            ctx.addArc(center: center, radius: radius, startAngle: seg.startAngle, endAngle: activeEnd, clockwise: false)
            ctx.strokePath()
        }

        // 12 o'clock tiny Nothing signal notch LED when load is elevated or pulsing
        if cpuFraction >= 0.72 || pulseBoost > 0.08 {
            let notch = CGPoint(x: center.x, y: center.y - radius - 0.5)
            fillCircle(ctx, center: notch, radius: 4.0, color: colors.signal.withAlphaComponent(0.26))
            fillCircle(ctx, center: notch, radius: 2.2, color: colors.signal)
        }
        ctx.restoreGState()
    }

    // MARK: - 3. Peak-Hold Stepped Dot-Column Mini Spectrum (16×6 Circular Dots + Red Peak Caps)

    static func drawPeakHoldDotBars(
        in ctx: CGContext,
        rect: CGRect,
        values: [Double],
        peaks: [Double],
        columns: Int = 16,
        rows: Int = 6,
        colors: HUDResolvedColors
    ) {
        guard rect.width > 12, rect.height > 8 else { return }
        let slice = Array(values.suffix(columns))
        let peakSlice = Array(peaks.suffix(columns))
        let pad = max(0, columns - slice.count)
        let cellW = rect.width / CGFloat(columns)
        let cellH = rect.height / CGFloat(rows)
        let rDot = min(cellW, cellH) * 0.29

        for c in 0 ..< columns {
            let idx = c - pad
            let val = (idx >= 0 && idx < slice.count) ? slice[idx] : 0
            let pk = (idx >= 0 && idx < peakSlice.count) ? max(val, peakSlice[idx]) : val
            let lit = idx >= 0 ? max(1, Int((min(100, max(0, val)) / 100.0 * Double(rows)).rounded())) : 0
            let pkRow = idx >= 0 ? min(rows - 1, max(lit - 1, Int((min(100, max(0, pk)) / 100.0 * Double(rows)).rounded()) - 1)) : -1

            for r in 0 ..< rows {
                let cx = rect.minX + CGFloat(c) * cellW + cellW * 0.5
                let cy = rect.maxY - (CGFloat(r) * cellH + cellH * 0.5)
                let col: NSColor
                if r == pkRow && pk >= 52 {
                    col = colors.signal
                } else if r < lit {
                    col = (c == columns - 1) ? colors.primaryInk : colors.dotMid
                } else {
                    col = colors.dotOff
                }
                fillCircle(ctx, center: CGPoint(x: cx, y: cy), radius: rDot, color: col)
            }
        }
    }

    // MARK: - 4. Progressive 28-Dot Memory Ring (Solid Ink 0–75% → Signal Red >75% High-Load Zone → Dim Free Track)

    static func drawDottedMemoryRing(
        in ctx: CGContext,
        rect: CGRect,
        appFrac: Double,
        wiredFrac: Double,
        compFrac: Double,
        totalPercent: Double,
        colors: HUDResolvedColors
    ) {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let rad = min(rect.width, rect.height) * 0.435
        let totalDots = 28
        let highZoneStart = Int((0.75 * Double(totalDots)).rounded(.down)) // >75% enters Nothing Red pressure zone

        let clampedTotal = min(1.0, max(0.0, totalPercent / 100.0))
        let usedDots = clampedTotal > 0.01 ? max(1, Int((clampedTotal * Double(totalDots)).rounded())) : 0

        for i in 0 ..< totalDots {
            let a = -.pi * 0.5 + (CGFloat(i) / CGFloat(totalDots)) * .pi * 2.0
            let pt = CGPoint(x: center.x + cos(a) * rad, y: center.y + sin(a) * rad)

            if i < usedDots {
                let isLeadingHead = (i == usedDots - 1)
                let isHighLoadZone = (i >= highZoneStart)

                if isLeadingHead {
                    // Subtle optical halo + crisp Nothing Signal Red leading cursor dot
                    fillCircle(ctx, center: pt, radius: 3.4, color: colors.signal.withAlphaComponent(0.24))
                    fillCircle(ctx, center: pt, radius: 2.15, color: colors.signal)
                } else if isHighLoadZone {
                    // Solid Nothing Signal Red dots for usage exceeding 75%
                    fillCircle(ctx, center: pt, radius: 1.85, color: colors.signal)
                } else {
                    // Solid primary ink dots for normal progressive usage (0–75%)
                    fillCircle(ctx, center: pt, radius: 1.80, color: colors.primaryInk)
                }
            } else {
                // Quiet dim track dots for free / available memory
                fillCircle(ctx, center: pt, radius: 1.15, color: colors.dotOff)
            }
        }

        let label = String(format: "%.0f%%", min(100, max(0, totalPercent)))
        let font = HUDFontCache.mono(size: 10.6, weight: .bold)
        let sz = measureText(label, font: font)
        drawText(
            label,
            at: CGPoint(x: center.x - sz.width * 0.5, y: center.y - sz.height * 0.5 - 0.5),
            font: font,
            color: colors.primaryInk
        )
    }

    // MARK: - 5. 12-Core Hi-Fi Dot Equalizer with Red Peak-Hold Caps

    static func draw12CoreEqualizer(
        in ctx: CGContext,
        rect: CGRect,
        values: [Double],
        peaks: [Double],
        labels: [String],
        colors: HUDResolvedColors
    ) {
        let count = max(1, min(12, values.isEmpty ? 12 : values.count))
        let rows = 7
        let labelH: CGFloat = 10.5
        let gridH = max(12, rect.height - labelH)
        let cellW = rect.width / CGFloat(count)
        let cellH = gridH / CGFloat(rows)
        let rDot = min(cellW, cellH) * 0.29

        for c in 0 ..< count {
            let val = c < values.count ? values[c] : 0
            let pk = c < peaks.count ? max(val, peaks[c]) : val
            let lit = max(1, Int((min(100, max(0, val)) / 100.0 * Double(rows)).rounded()))
            let pkRow = min(rows - 1, max(lit - 1, Int((min(100, max(0, pk)) / 100.0 * Double(rows)).rounded()) - 1))

            for r in 0 ..< rows {
                let cx = rect.minX + CGFloat(c) * cellW + cellW * 0.5
                let cy = rect.minY + gridH - (CGFloat(r) * cellH + cellH * 0.5)
                let col: NSColor
                if r == pkRow && pk >= 55 {
                    col = colors.signal
                } else if r < lit {
                    let isPerfTier = (c < count / 2)
                    col = isPerfTier ? colors.primaryInk : colors.dotMid
                } else {
                    col = colors.dotOff
                }
                fillCircle(ctx, center: CGPoint(x: cx, y: cy), radius: rDot, color: col)
            }

            if c < labels.count {
                let isClusterStart = (c == 0) || (labels[c] != labels[c - 1])
                let f = HUDFontCache.mono(size: 6.8, weight: .bold)
                let sz = measureText(labels[c], font: f)
                drawText(
                    labels[c],
                    at: CGPoint(x: rect.minX + CGFloat(c) * cellW + (cellW - sz.width) * 0.5, y: rect.minY + gridH + 1.5),
                    font: f,
                    color: isClusterStart ? colors.secondaryInk : colors.tertiaryInk
                )
            }
        }
    }

    // MARK: - 6. Segmented Hardware LED Progress Bar (GPU / SSD)

    static func drawSegmentedLEDBar(
        in ctx: CGContext,
        rect: CGRect,
        fraction: Double,
        segments: Int = 14,
        highlightHotTail: Bool,
        activeColor: NSColor,
        colors: HUDResolvedColors
    ) {
        let gap: CGFloat = 2.6
        let segW = (rect.width - gap * CGFloat(segments - 1)) / CGFloat(segments)
        let clamped = min(1.0, max(0.0, fraction))
        let lit = clamped > 0.01 ? max(1, Int((clamped * Double(segments)).rounded())) : 0

        for i in 0 ..< segments {
            let x = rect.minX + CGFloat(i) * (segW + gap)
            let segRect = CGRect(x: x, y: rect.minY, width: segW, height: rect.height)
            let col: NSColor
            if i < lit {
                col = (highlightHotTail && i >= segments - 3) ? colors.signal : activeColor
            } else {
                col = colors.dotOff
            }
            fillCapsule(ctx, rect: segRect, color: col)
        }
    }

    // MARK: - 7. Interactive 60s Scrubbable Nothing Recorder Dot Waveform

    static func drawScrubDotWaveform(
        in ctx: CGContext,
        rect: CGRect,
        values: [Double],
        scrubIndex: Int?,
        columns: Int = 24,
        rows: Int = 7,
        colors: HUDResolvedColors
    ) {
        guard rect.width > 12, rect.height > 8 else { return }
        let slice = Array(values.suffix(columns))
        let pad = max(0, columns - slice.count)
        let cellW = rect.width / CGFloat(columns)
        let cellH = rect.height / CGFloat(rows)
        let rDot = min(cellW, cellH) * 0.27
        let focusCol = scrubIndex ?? (columns - 1)

        for c in 0 ..< columns {
            let idx = c - pad
            let val = (idx >= 0 && idx < slice.count) ? slice[idx] : 0
            let lit = idx >= 0 ? max(1, Int((min(100, max(0, val)) / 100.0 * Double(rows)).rounded())) : 0
            let isFocus = (c == focusCol)

            if isFocus && scrubIndex != nil {
                fillRoundedRect(
                    ctx,
                    rect: CGRect(x: rect.minX + CGFloat(c) * cellW + 0.5, y: rect.minY, width: cellW - 1, height: rect.height),
                    radius: 3.0,
                    color: colors.subtleFill
                )
            }

            for r in 0 ..< rows {
                let cx = rect.minX + CGFloat(c) * cellW + cellW * 0.5
                let cy = rect.maxY - (CGFloat(r) * cellH + cellH * 0.5)
                let col: NSColor
                if r == lit - 1 && lit > 0 && (val >= 62 || isFocus) {
                    col = colors.signal
                } else if r < lit {
                    col = isFocus ? colors.primaryInk : colors.dotMid
                } else {
                    col = colors.dotOff
                }
                let radius = (isFocus && r < lit) ? rDot * 1.15 : rDot
                fillCircle(ctx, center: CGPoint(x: cx, y: cy), radius: radius, color: col)
            }
        }
    }
}
