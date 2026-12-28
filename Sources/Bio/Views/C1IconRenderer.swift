import AppKit
import CoreGraphics
import ImageIO
import os
import BioCore

public enum C1GlyphKind: Int, Hashable, Sendable {
    case cpu
    case ram
    case gpu
    case ssd
    case net
    case overview
    case processes
    case details
    case kuma
    case pin
    case pinFilled
    case sliders
    case close
    case clock
    case arrowDown
    case arrowUp
    case check
    case sparkle
    case snowflake
}

extension InspectSection {
    var glyphKind: C1GlyphKind {
        switch self {
        case .overview: return .overview
        case .device: return .ssd
        case .processes: return .processes
        case .details: return .details
        }
    }
}

/// Pure CoreGraphics 2× Retina C1 Precision Hardware Hairline Icon Cache.
@MainActor
enum C1IconRenderer {
    private struct Key: Hashable {
        let kind: C1GlyphKind
        let sizePx: Int
        let lwTenths: Int
        let inkRGBA: UInt32
        let accentRGBA: UInt32
    }

    private static var cache: [Key: CGImage] = [:]

    static func draw(
        _ kind: C1GlyphKind,
        in ctx: CGContext,
        rect: CGRect,
        lineWidth: CGFloat = 1.25,
        ink: NSColor,
        accent: NSColor
    ) {
        let size = min(rect.width, rect.height)
        guard let cg = cgImage(kind: kind, size: size, lineWidth: lineWidth, ink: ink, accent: accent) else {
            return
        }
        // In a flipped NSView context, CGContext.draw draws images upside-down unless we flip locally.
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1.0, y: -1.0)
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: rect.width, height: rect.height))
        ctx.restoreGState()
    }

    static func cgImage(
        kind: C1GlyphKind,
        size: CGFloat,
        lineWidth: CGFloat = 1.25,
        ink: NSColor,
        accent: NSColor
    ) -> CGImage? {
        let key = Key(
            kind: kind,
            sizePx: max(16, Int((size * 2).rounded())),
            lwTenths: Int((lineWidth * 10).rounded()),
            inkRGBA: pack(ink),
            accentRGBA: pack(accent)
        )
        if let hit = cache[key] {
            return hit
        }

        let px = key.sizePx
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(
            data: nil,
            width: px,
            height: px,
            bitsPerComponent: 8,
            bytesPerRow: px * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        ctx.setShouldAntialias(true)
        ctx.setAllowsAntialiasing(true)
        let scale = CGFloat(px) / max(1, size)
        ctx.scaleBy(x: scale, y: scale)
        // Top-left origin
        ctx.translateBy(x: 0, y: size)
        ctx.scaleBy(x: 1.0, y: -1.0)

        drawGlyph(kind, in: ctx, s: size, lw: lineWidth, ink: ink, accent: accent)

        guard let cg = ctx.makeImage() else { return nil }
        if cache.count > 160 {
            cache.removeAll(keepingCapacity: true)
        }
        cache[key] = cg
        return cg
    }

    private static func pack(_ color: NSColor) -> UInt32 {
        let c = color.usingColorSpace(.sRGB) ?? color
        let r = UInt32(max(0, min(255, Int((c.redComponent * 255).rounded()))))
        let g = UInt32(max(0, min(255, Int((c.greenComponent * 255).rounded()))))
        let b = UInt32(max(0, min(255, Int((c.blueComponent * 255).rounded()))))
        let a = UInt32(max(0, min(255, Int((c.alphaComponent * 255).rounded()))))
        return (r << 24) | (g << 16) | (b << 8) | a
    }

    private static func strokeRounded(_ ctx: CGContext, rect: CGRect, r: CGFloat, color: NSColor, lw: CGFloat) {
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(lw)
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil))
        ctx.strokePath()
    }

    private static func fillRounded(_ ctx: CGContext, rect: CGRect, r: CGFloat, color: NSColor) {
        ctx.setFillColor(color.cgColor)
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil))
        ctx.fillPath()
    }

    private static func drawGlyph(_ kind: C1GlyphKind, in ctx: CGContext, s: CGFloat, lw: CGFloat, ink: NSColor, accent: NSColor) {
        let cx = s * 0.5
        let cy = s * 0.5
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setLineWidth(lw)

        switch kind {
        case .cpu:
            let outer = CGRect(x: cx - s * 0.37, y: cy - s * 0.37, width: s * 0.74, height: s * 0.74)
            strokeRounded(ctx, rect: outer, r: s * 0.16, color: ink, lw: lw)
            let die = CGRect(x: cx - s * 0.17, y: cy - s * 0.17, width: s * 0.34, height: s * 0.34)
            strokeRounded(ctx, rect: die, r: s * 0.08, color: accent, lw: lw)
            let dotR = s * 0.042
            ctx.setFillColor(accent.cgColor)
            ctx.fillEllipse(in: CGRect(x: outer.minX + s * 0.10, y: outer.minY + s * 0.10, width: dotR * 2, height: dotR * 2))
            ctx.setStrokeColor(ink.withAlphaComponent(0.45).cgColor)
            ctx.setLineWidth(lw * 0.85)
            ctx.move(to: CGPoint(x: die.minX + s * 0.06, y: die.maxY - s * 0.06))
            ctx.addLine(to: CGPoint(x: die.maxX - s * 0.06, y: die.minY + s * 0.06))
            ctx.strokePath()

        case .ram:
            let pcb = CGRect(x: cx - s * 0.43, y: cy - s * 0.23, width: s * 0.86, height: s * 0.39)
            strokeRounded(ctx, rect: pcb, r: s * 0.07, color: ink, lw: lw)
            let chipW = s * 0.16, chipH = s * 0.16
            for i in 0 ..< 3 {
                let x = pcb.minX + s * 0.11 + CGFloat(i) * s * 0.24
                let r = CGRect(x: x, y: pcb.midY - chipH * 0.5, width: chipW, height: chipH)
                if i == 1 {
                    fillRounded(ctx, rect: r, r: s * 0.03, color: accent.withAlphaComponent(0.24))
                    strokeRounded(ctx, rect: r, r: s * 0.03, color: accent, lw: lw * 0.92)
                } else {
                    strokeRounded(ctx, rect: r, r: s * 0.03, color: ink.withAlphaComponent(0.82), lw: lw * 0.88)
                }
            }
            ctx.setStrokeColor(ink.cgColor)
            ctx.setLineWidth(lw)
            for dx: CGFloat in [-0.31, -0.19, -0.07, 0.12, 0.24, 0.35] {
                ctx.move(to: CGPoint(x: cx + s * dx, y: pcb.maxY))
                ctx.addLine(to: CGPoint(x: cx + s * dx, y: pcb.maxY + s * 0.11))
            }
            ctx.strokePath()

        case .gpu:
            let r = s * 0.39
            ctx.setStrokeColor(ink.cgColor)
            ctx.strokeEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
            for k in 0 ..< 3 {
                let a0 = CGFloat(k) * (2.0 * .pi / 3.0) - 0.35
                let aMid = a0 - 0.55
                let aEnd = a0 - 1.05
                ctx.move(to: CGPoint(x: cx + cos(a0) * s * 0.11, y: cy + sin(a0) * s * 0.11))
                ctx.addQuadCurve(
                    to: CGPoint(x: cx + cos(aEnd) * s * 0.34, y: cy + sin(aEnd) * s * 0.34),
                    control: CGPoint(x: cx + cos(aMid) * s * 0.28, y: cy + sin(aMid) * s * 0.28)
                )
            }
            ctx.strokePath()
            let hubR = s * 0.095
            ctx.setFillColor(accent.cgColor)
            ctx.fillEllipse(in: CGRect(x: cx - hubR, y: cy - hubR, width: hubR * 2, height: hubR * 2))

        case .ssd:
            let box = CGRect(x: cx - s * 0.35, y: cy - s * 0.39, width: s * 0.70, height: s * 0.78)
            strokeRounded(ctx, rect: box, r: s * 0.14, color: ink, lw: lw)
            let pc = CGPoint(x: cx, y: cy - s * 0.08)
            ctx.setStrokeColor(ink.cgColor)
            ctx.beginPath()
            ctx.addArc(center: pc, radius: s * 0.18, startAngle: -.pi * 0.25, endAngle: .pi * 1.25, clockwise: false)
            ctx.strokePath()
            let spR = s * 0.045
            ctx.setFillColor(ink.withAlphaComponent(0.72).cgColor)
            ctx.fillEllipse(in: CGRect(x: pc.x - spR, y: pc.y - spR, width: spR * 2, height: spR * 2))
            ctx.move(to: CGPoint(x: box.minX + s * 0.13, y: box.maxY - s * 0.15))
            ctx.addLine(to: CGPoint(x: box.minX + s * 0.34, y: box.maxY - s * 0.15))
            ctx.strokePath()
            let ledR = s * 0.05
            ctx.setFillColor(accent.cgColor)
            ctx.fillEllipse(in: CGRect(x: box.maxX - s * 0.20, y: box.maxY - s * 0.20, width: ledR * 2, height: ledR * 2))

        case .net:
            let r = s * 0.33
            ctx.setStrokeColor(ink.cgColor)
            ctx.beginPath()
            ctx.addArc(center: CGPoint(x: cx, y: cy), radius: r, startAngle: -.pi + 0.18, endAngle: -0.35, clockwise: false)
            ctx.strokePath()
            let tr = CGPoint(x: cx + cos(-0.35) * r, y: cy + sin(-0.35) * r)
            ctx.move(to: CGPoint(x: tr.x - s * 0.12, y: tr.y - s * 0.03))
            ctx.addLine(to: tr)
            ctx.addLine(to: CGPoint(x: tr.x + s * 0.02, y: tr.y - s * 0.13))
            ctx.strokePath()

            ctx.setStrokeColor(accent.cgColor)
            ctx.beginPath()
            ctx.addArc(center: CGPoint(x: cx, y: cy), radius: r, startAngle: 0.18, endAngle: .pi - 0.35, clockwise: false)
            ctx.strokePath()
            let bl = CGPoint(x: cx + cos(.pi - 0.35) * r, y: cy + sin(.pi - 0.35) * r)
            ctx.move(to: CGPoint(x: bl.x + s * 0.12, y: bl.y + s * 0.03))
            ctx.addLine(to: bl)
            ctx.addLine(to: CGPoint(x: bl.x - s * 0.02, y: bl.y + s * 0.13))
            ctx.strokePath()

            let nodeR = s * 0.075
            ctx.setFillColor(accent.cgColor)
            ctx.fillEllipse(in: CGRect(x: cx - nodeR, y: cy - nodeR, width: nodeR * 2, height: nodeR * 2))

        case .overview:
            let cell = s * 0.29, gap = s * 0.10
            let pts: [(CGFloat, CGFloat, Bool)] = [
                (-cell - gap * 0.5, -cell - gap * 0.5, true),
                (gap * 0.5, -cell - gap * 0.5, false),
                (-cell - gap * 0.5, gap * 0.5, false),
                (gap * 0.5, gap * 0.5, false)
            ]
            for (dx, dy, lit) in pts {
                let r = CGRect(x: cx + dx, y: cy + dy, width: cell, height: cell)
                if lit {
                    fillRounded(ctx, rect: r, r: s * 0.08, color: accent.withAlphaComponent(0.24))
                    strokeRounded(ctx, rect: r, r: s * 0.08, color: accent, lw: lw)
                } else {
                    strokeRounded(ctx, rect: r, r: s * 0.08, color: ink, lw: lw)
                }
            }

        case .processes:
            let xs: [CGFloat] = [-0.28, -0.095, 0.095, 0.28]
            let hs: [CGFloat] = [0.24, 0.52, 0.36, 0.66]
            ctx.setLineWidth(lw * 1.15)
            for i in 0 ..< 4 {
                let x = cx + s * xs[i]
                ctx.setStrokeColor((i == 3 ? accent : ink).cgColor)
                ctx.move(to: CGPoint(x: x, y: cy + s * 0.30))
                ctx.addLine(to: CGPoint(x: x, y: cy + s * 0.30 - s * hs[i]))
                ctx.strokePath()
            }

        case .details:
            let grid: [(CGFloat, CGFloat, Bool)] = [
                (-0.24, -0.24, false), (0, -0.24, false), (0.24, -0.24, true),
                (-0.24, 0, false), (0, 0, true), (0.24, 0, false),
                (-0.24, 0.24, false), (0, 0.24, false), (0.24, 0.24, false)
            ]
            for (dx, dy, lit) in grid {
                let r = lit ? s * 0.082 : s * 0.055
                ctx.setFillColor((lit ? accent : ink.withAlphaComponent(0.80)).cgColor)
                ctx.fillEllipse(in: CGRect(x: cx + s * dx - r, y: cy + s * dy - r, width: r * 2, height: r * 2))
            }

        case .kuma:
            let earR = s * 0.11
            let head = CGRect(x: cx - s * 0.37, y: cy - s * 0.26, width: s * 0.74, height: s * 0.56)
            ctx.setStrokeColor(ink.cgColor)
            ctx.beginPath()
            ctx.addArc(center: CGPoint(x: cx - s * 0.24, y: cy - s * 0.20), radius: earR, startAngle: .pi * 0.82, endAngle: -.pi * 0.18, clockwise: false)
            ctx.strokePath()
            ctx.beginPath()
            ctx.addArc(center: CGPoint(x: cx + s * 0.24, y: cy - s * 0.20), radius: earR, startAngle: .pi * 1.18, endAngle: .pi * 0.18, clockwise: false)
            ctx.strokePath()
            ctx.strokeEllipse(in: head)
            ctx.setFillColor(accent.cgColor)
            ctx.fillEllipse(in: CGRect(x: cx - s * 0.065, y: cy + s * 0.04, width: s * 0.13, height: s * 0.085))

        case .pin, .pinFilled:
            let isFilled = (kind == .pinFilled)
            let strokeColor = isFilled ? accent : ink
            ctx.setStrokeColor(strokeColor.cgColor)
            ctx.setFillColor(accent.cgColor)
            // Classic minimal thumbtack tilted slightly or vertical Swiss pin
            let head = CGMutablePath()
            head.move(to: CGPoint(x: cx - s * 0.22, y: cy - s * 0.32))
            head.addLine(to: CGPoint(x: cx + s * 0.22, y: cy - s * 0.32))
            head.addLine(to: CGPoint(x: cx + s * 0.15, y: cy - s * 0.06))
            head.addLine(to: CGPoint(x: cx + s * 0.28, y: cy + s * 0.08))
            head.addLine(to: CGPoint(x: cx - s * 0.28, y: cy + s * 0.08))
            head.addLine(to: CGPoint(x: cx - s * 0.15, y: cy - s * 0.06))
            head.closeSubpath()
            if isFilled {
                ctx.addPath(head)
                ctx.fillPath()
            } else {
                ctx.addPath(head)
                ctx.strokePath()
            }
            ctx.move(to: CGPoint(x: cx, y: cy + s * 0.08))
            ctx.addLine(to: CGPoint(x: cx, y: cy + s * 0.37))
            ctx.strokePath()

        case .sliders:
            let ys: [CGFloat] = [-0.24, 0.0, 0.24]
            let knobs: [CGFloat] = [0.16, -0.16, 0.06]
            ctx.setStrokeColor(ink.cgColor)
            for i in 0 ..< 3 {
                let y = cy + s * ys[i]
                let kx = cx + s * knobs[i]
                let kr = s * 0.095
                ctx.setStrokeColor(ink.cgColor)
                ctx.move(to: CGPoint(x: cx - s * 0.36, y: y))
                ctx.addLine(to: CGPoint(x: kx - kr, y: y))
                ctx.move(to: CGPoint(x: kx + kr, y: y))
                ctx.addLine(to: CGPoint(x: cx + s * 0.36, y: y))
                ctx.strokePath()
                ctx.setStrokeColor((i == 1 ? accent : ink).cgColor)
                ctx.strokeEllipse(in: CGRect(x: kx - kr, y: y - kr, width: kr * 2, height: kr * 2))
            }

        case .close:
            ctx.setStrokeColor(ink.cgColor)
            let d = s * 0.25
            ctx.move(to: CGPoint(x: cx - d, y: cy - d))
            ctx.addLine(to: CGPoint(x: cx + d, y: cy + d))
            ctx.move(to: CGPoint(x: cx + d, y: cy - d))
            ctx.addLine(to: CGPoint(x: cx - d, y: cy + d))
            ctx.strokePath()

        case .clock:
            let r = s * 0.36
            ctx.setStrokeColor(ink.cgColor)
            ctx.strokeEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
            ctx.move(to: CGPoint(x: cx, y: cy - r * 0.52))
            ctx.addLine(to: CGPoint(x: cx, y: cy))
            ctx.addLine(to: CGPoint(x: cx + r * 0.42, y: cy + r * 0.22))
            ctx.strokePath()

        case .arrowDown:
            ctx.setStrokeColor(accent.cgColor)
            ctx.move(to: CGPoint(x: cx, y: cy - s * 0.30))
            ctx.addLine(to: CGPoint(x: cx, y: cy + s * 0.28))
            ctx.move(to: CGPoint(x: cx - s * 0.22, y: cy + s * 0.06))
            ctx.addLine(to: CGPoint(x: cx, y: cy + s * 0.29))
            ctx.addLine(to: CGPoint(x: cx + s * 0.22, y: cy + s * 0.06))
            ctx.strokePath()

        case .arrowUp:
            ctx.setStrokeColor(accent.cgColor)
            ctx.move(to: CGPoint(x: cx, y: cy + s * 0.30))
            ctx.addLine(to: CGPoint(x: cx, y: cy - s * 0.28))
            ctx.move(to: CGPoint(x: cx - s * 0.22, y: cy - s * 0.06))
            ctx.addLine(to: CGPoint(x: cx, y: cy - s * 0.29))
            ctx.addLine(to: CGPoint(x: cx + s * 0.22, y: cy - s * 0.06))
            ctx.strokePath()

        case .check:
            ctx.setStrokeColor(accent.cgColor)
            ctx.move(to: CGPoint(x: cx - s * 0.26, y: cy + s * 0.02))
            ctx.addLine(to: CGPoint(x: cx - s * 0.06, y: cy + s * 0.24))
            ctx.addLine(to: CGPoint(x: cx + s * 0.28, y: cy - s * 0.22))
            ctx.strokePath()

        case .sparkle:
            ctx.setFillColor(accent.cgColor)
            let p = CGMutablePath()
            p.move(to: CGPoint(x: cx, y: cy - s * 0.42))
            p.addQuadCurve(to: CGPoint(x: cx + s * 0.42, y: cy), control: CGPoint(x: cx + s * 0.08, y: cy - s * 0.08))
            p.addQuadCurve(to: CGPoint(x: cx, y: cy + s * 0.42), control: CGPoint(x: cx + s * 0.08, y: cy + s * 0.08))
            p.addQuadCurve(to: CGPoint(x: cx - s * 0.42, y: cy), control: CGPoint(x: cx - s * 0.08, y: cy + s * 0.08))
            p.addQuadCurve(to: CGPoint(x: cx, y: cy - s * 0.42), control: CGPoint(x: cx - s * 0.08, y: cy - s * 0.08))
            p.closeSubpath()
            ctx.addPath(p)
            ctx.fillPath()

        case .snowflake:
            ctx.setStrokeColor(accent.cgColor)
            for k in 0 ..< 3 {
                let a = CGFloat(k) * .pi / 3.0
                let dx = cos(a) * s * 0.36
                let dy = sin(a) * s * 0.36
                ctx.move(to: CGPoint(x: cx - dx, y: cy - dy))
                ctx.addLine(to: CGPoint(x: cx + dx, y: cy + dy))
            }
            ctx.strokePath()
        }
    }
}

/// Loads studio-rendered transparent 3D Kuma polar bear cutouts as 160px Retina thumbnails (cached once).
enum BearAssetCache {
    private static let cache = OSAllocatedUnfairLock<[BearMoodState: CGImage]>(initialState: [:])

    static func cgImage(for mood: BearMoodState, maxPixelSize: Int = 160) -> CGImage? {
        if let hit = cache.withLock({ $0[mood] }) {
            return hit
        }
        guard let url = resolveAssetURL(for: mood),
              let src = CGImageSourceCreateWithURL(url as CFURL, nil)
        else {
            return nil
        }

        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let rawCG = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else {
            return nil
        }
        // Re-render once onto a tiny plain 8-bit sRGB CPU bitmap (~100 KB) so CoreAnimation
        // never spins up the 188 MB Metal GPU CA::CG::AccelRenderer to color-convert/resample the PNG!
        let w = rawCG.width
        let h = rawCG.height
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let normalizedCG: CGImage
        if let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) {
            ctx.interpolationQuality = .high
            ctx.draw(rawCG, in: CGRect(x: 0, y: 0, width: w, height: h))
            normalizedCG = ctx.makeImage() ?? rawCG
        } else {
            normalizedCG = rawCG
        }
        cache.withLock { $0[mood] = normalizedCG }
        return normalizedCG
    }

    static func nsImage(for mood: BearMoodState) -> NSImage? {
        guard let cg = cgImage(for: mood, maxPixelSize: 256) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    static func assetURL(for mood: BearMoodState, suffix: String = "") -> URL? {
        resolveAssetURL(for: mood, suffix: suffix)
    }

    private static func resolveAssetURL(for mood: BearMoodState, suffix: String = "") -> URL? {
        let baseName: String
        switch mood {
        case .chill: baseName = "bear_chill"
        case .working: baseName = "bear_working"
        case .busy: baseName = "bear_busy"
        case .overheated: baseName = "bear_hot"
        }
        let filename = baseName + suffix

        if let url = Bundle.main.url(forResource: filename, withExtension: "png", subdirectory: "Mascot") {
            return url
        }
        if let url = Bundle.main.url(forResource: filename, withExtension: "png") {
            return url
        }
        if let execDir = Bundle.main.executableURL?.deletingLastPathComponent() {
            let devURL = execDir.appendingPathComponent("Mascot/\(filename).png")
            if FileManager.default.fileExists(atPath: devURL.path) {
                return devURL
            }
        }
        let cwdURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/Mascot/\(filename).png")
        if FileManager.default.fileExists(atPath: cwdURL.path) {
            return cwdURL
        }
        // Fallback resolved relative to this source file for unbundled `swift run` / `swift test`
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // Views/
            .deletingLastPathComponent() // Bio/
            .deletingLastPathComponent() // Sources/
            .deletingLastPathComponent() // Repo root
        let fallback = repoRoot.appendingPathComponent("Resources/Mascot/\(filename).png")
        if FileManager.default.fileExists(atPath: fallback.path) {
            return fallback
        }
        return nil
    }
}

/// Lightweight 16×16 (32×32px) cached app icons for running processes (never re-decodes 1024px .icns).
@MainActor
enum ProcessIconCache {
    private static var cache: [Int32: CGImage] = [:]
    private static var missingPids: Set<Int32> = []

    static func cgImage(for pid: Int32) -> CGImage? {
        if let hit = cache[pid] {
            return hit
        }
        if missingPids.contains(pid) {
            return nil
        }
        guard let raw = NSRunningApplication(processIdentifier: pid)?.icon else {
            if missingPids.count > 128 { missingPids.removeAll(keepingCapacity: true) }
            missingPids.insert(pid)
            return nil
        }
        let px = 32
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(
            data: nil,
            width: px,
            height: px,
            bitsPerComponent: 8,
            bytesPerRow: px * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        let rect = CGRect(x: 0, y: 0, width: px, height: px)
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 7, cornerHeight: 7, transform: nil))
        ctx.clip()
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        raw.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
        NSGraphicsContext.restoreGraphicsState()

        guard let cg = ctx.makeImage() else { return nil }
        if cache.count > 48 {
            cache.removeAll(keepingCapacity: true)
        }
        cache[pid] = cg
        return cg
    }
}
