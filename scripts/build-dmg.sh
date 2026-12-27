#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
DIST_DIR="${ROOT_DIR}/dist"
APP_NAME="Bio"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"
VOL_NAME="Bio"
STYLE="dark"
SKIP_APP_BUILD=0
PREVIEW_OUT=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --style)
            STYLE="${2:-dark}"
            shift 2
            ;;
        --skip-app-build)
            SKIP_APP_BUILD=1
            shift
            ;;
        --preview-out)
            PREVIEW_OUT="${2:-}"
            shift 2
            ;;
        -h|--help)
            echo "Usage: $0 [--style dark|light] [--skip-app-build] [--preview-out /path/to/preview.png]"
            exit 0
            ;;
        *)
            echo "Unknown argument: $1" >&2
            exit 1
            ;;
    esac
done

if [[ "${STYLE}" != "dark" && "${STYLE}" != "light" ]]; then
    echo "Invalid --style '${STYLE}'. Expected 'dark' or 'light'." >&2
    exit 1
fi

if [[ "${SKIP_APP_BUILD}" -eq 0 || ! -d "${APP_BUNDLE}" ]]; then
    echo "==> [1/6] Building ${APP_NAME}.app via build-app.sh..."
    "${SCRIPT_DIR}/build-app.sh"
else
    echo "==> [1/6] Reusing existing ${APP_BUNDLE} (--skip-app-build)..."
fi

VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "${APP_BUNDLE}/Contents/Info.plist" 2>/dev/null || echo "1.0.0")"
ARCH="$(uname -m)"
FINAL_DMG="${DIST_DIR}/${APP_NAME}-${VERSION}-${ARCH}.dmg"

WORK_DIR="$(mktemp -d)"
STAGE_DIR="${WORK_DIR}/stage"
TEMP_DMG="${WORK_DIR}/${APP_NAME}-temp.dmg"
BG_TIFF="${WORK_DIR}/dmg_bg.tiff"
MOUNT_DEV=""
MOUNT_DIR=""

cleanup() {
    if [[ -n "${MOUNT_DEV}" ]]; then
        hdiutil detach "${MOUNT_DEV}" -quiet 2>/dev/null || hdiutil detach "${MOUNT_DEV}" -force -quiet 2>/dev/null || true
    fi
    rm -rf "${WORK_DIR}"
}
trap cleanup EXIT

echo "==> [2/6] Rendering Retina DMG installer canvas (660×400 @ 1x+2x TIFF, style=${STYLE})..."
BRAND_PNG="${ROOT_DIR}/Resources/Brand/BioAppIcon.png"
if [[ ! -f "${BRAND_PNG}" ]]; then
    BRAND_PNG="${APP_BUNDLE}/Contents/Resources/Brand/BioAppIcon.png"
fi

swift - "${BG_TIFF}" "${STYLE}" "${VERSION}" "${PREVIEW_OUT}" "${BRAND_PNG}" <<'SWIFT_DMG_ART'
import AppKit
import CoreGraphics
import Foundation

let tiffOutPath = CommandLine.arguments[1]
let styleArg = CommandLine.arguments[2]
let versionStr = CommandLine.arguments[3]
let previewOutPath = CommandLine.arguments[4]
let brandIconPath = CommandLine.arguments[5]
let isDark = (styleArg != "light")

let canvasW: CGFloat = 660
let canvasH: CGFloat = 400
let leftCenter = CGPoint(x: 185, y: 186)
let rightCenter = CGPoint(x: 475, y: 186)

func rgb(_ hex: UInt32, _ a: CGFloat = 1.0) -> NSColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
        green: CGFloat((hex >> 8) & 0xFF) / 255.0,
        blue: CGFloat(hex & 0xFF) / 255.0,
        alpha: a
    )
}

func roundedFont(_ size: CGFloat, weight: NSFont.Weight) -> NSFont {
    let base = NSFont.systemFont(ofSize: size, weight: weight)
    if let desc = base.fontDescriptor.withDesign(.rounded), let f = NSFont(descriptor: desc, size: size) {
        return f
    }
    return base
}

func monoFont(_ size: CGFloat, weight: NSFont.Weight) -> NSFont {
    NSFont.monospacedSystemFont(ofSize: size, weight: weight)
}

func drawText(_ str: String, at pt: CGPoint, font: NSFont, color: NSColor) {
    (str as NSString).draw(at: pt, withAttributes: [.font: font, .foregroundColor: color])
}

func drawCenteredText(_ str: String, centerX: CGFloat, y: CGFloat, font: NSFont, color: NSColor) {
    let sz = (str as NSString).size(withAttributes: [.font: font])
    drawText(str, at: CGPoint(x: centerX - sz.width * 0.5, y: y), font: font, color: color)
}

func drawDMGBackground(in ctx: CGContext, width w: CGFloat, height h: CGFloat) {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!

    // Palette
    let bgTop = isDark ? rgb(0x111318) : rgb(0xF6F7F9)
    let bgBot = isDark ? rgb(0x090B0E) : rgb(0xEAECEF)
    let dotGridCol = isDark ? rgb(0xFFFFFF, 0.072) : rgb(0x111214, 0.082)
    let signalRed = isDark ? rgb(0xFF2E38) : rgb(0xD71921)
    let primaryInk = isDark ? rgb(0xF4F5F7, 0.96) : rgb(0x111214, 0.94)
    let secondaryInk = isDark ? rgb(0xF4F5F7, 0.60) : rgb(0x111214, 0.58)
    let tertiaryInk = isDark ? rgb(0xF4F5F7, 0.36) : rgb(0x111214, 0.38)
    let tileFill = isDark ? rgb(0xFFFFFF, 0.042) : rgb(0xFFFFFF, 0.74)
    let tileBorder = isDark ? rgb(0xFFFFFF, 0.095) : rgb(0x111214, 0.09)
    let dividerCol = isDark ? rgb(0xFFFFFF, 0.11) : rgb(0x111214, 0.10)

    // 1. Base gradient
    if let grad = CGGradient(colorsSpace: cs, colors: [bgTop.cgColor, bgBot.cgColor] as CFArray, locations: [0, 1]) {
        ctx.drawLinearGradient(grad, start: CGPoint(x: w * 0.5, y: 0), end: CGPoint(x: w * 0.5, y: h), options: [])
    }

    // 2. Soft radial ambient glow behind Bio app plinth & subtle neutral glow behind Applications target
    if let redGlow = CGGradient(
        colorsSpace: cs,
        colors: [signalRed.withAlphaComponent(isDark ? 0.11 : 0.06).cgColor, signalRed.withAlphaComponent(0).cgColor] as CFArray,
        locations: [0, 1]
    ) {
        ctx.drawRadialGradient(redGlow, startCenter: leftCenter, startRadius: 10, endCenter: leftCenter, endRadius: 155, options: [])
    }
    if let coolGlow = CGGradient(
        colorsSpace: cs,
        colors: [(isDark ? rgb(0xFFFFFF, 0.045) : rgb(0x111214, 0.035)).cgColor, rgb(0x000000, 0).cgColor] as CFArray,
        locations: [0, 1]
    ) {
        ctx.drawRadialGradient(coolGlow, startCenter: rightCenter, startRadius: 10, endCenter: rightCenter, endRadius: 145, options: [])
    }

    // 3. Architectural Nothing 16pt circular micro-dot grid
    ctx.setFillColor(dotGridCol.cgColor)
    for gx in stride(from: 10.0, to: Double(w), by: 16.0) {
        for gy in stride(from: 10.0, to: Double(h), by: 16.0) {
            ctx.fillEllipse(in: CGRect(x: gx - 0.65, y: gy - 0.65, width: 1.3, height: 1.3))
        }
    }

    // 4. Top Architectural Header Strip
    ctx.setFillColor(signalRed.withAlphaComponent(0.24).cgColor)
    ctx.fillEllipse(in: CGRect(x: 34 - 6, y: 40 - 6, width: 12, height: 12))
    ctx.setFillColor(signalRed.cgColor)
    ctx.fillEllipse(in: CGRect(x: 34 - 3.2, y: 40 - 3.2, width: 6.4, height: 6.4))

    drawText(
        "BIO // MACOS INSTALLER",
        at: CGPoint(x: 47, y: 33.5),
        font: monoFont(10.8, weight: .bold),
        color: primaryInk
    )

    let badgeStr = "v\(versionStr) · APPLE SILICON"
    let badgeFont = monoFont(9.2, weight: .semibold)
    let badgeW = (badgeStr as NSString).size(withAttributes: [.font: badgeFont]).width + 20
    let badgeRect = CGRect(x: w - 34 - badgeW, y: 29, width: badgeW, height: 22)
    ctx.setFillColor(tileFill.cgColor)
    ctx.addPath(CGPath(roundedRect: badgeRect, cornerWidth: 11, cornerHeight: 11, transform: nil))
    ctx.fillPath()
    ctx.setStrokeColor(tileBorder.cgColor)
    ctx.setLineWidth(0.8)
    ctx.addPath(CGPath(roundedRect: badgeRect.insetBy(dx: 0.4, dy: 0.4), cornerWidth: 11, cornerHeight: 11, transform: nil))
    ctx.strokePath()
    drawCenteredText(badgeStr, centerX: badgeRect.midX, y: badgeRect.minY + 5.2, font: badgeFont, color: secondaryInk)

    // Dashed top rule
    ctx.saveGState()
    ctx.setStrokeColor(dividerCol.cgColor)
    ctx.setLineWidth(0.85)
    ctx.setLineDash(phase: 0, lengths: [3, 3])
    ctx.move(to: CGPoint(x: 34, y: 66))
    ctx.addLine(to: CGPoint(x: w - 34, y: 66))
    ctx.strokePath()
    ctx.restoreGState()

    // 5. Left App Plinth (`Bio.app` rests centered at leftCenter)
    let plinthSize: CGFloat = 128
    let leftPlinth = CGRect(
        x: leftCenter.x - plinthSize * 0.5,
        y: leftCenter.y - plinthSize * 0.5,
        width: plinthSize,
        height: plinthSize
    )
    let plinthPath = CGPath(roundedRect: leftPlinth, cornerWidth: 28, cornerHeight: 28, transform: nil)
    ctx.setFillColor(tileFill.cgColor)
    ctx.addPath(plinthPath)
    ctx.fillPath()
    ctx.setStrokeColor(tileBorder.cgColor)
    ctx.setLineWidth(1.0)
    ctx.addPath(CGPath(roundedRect: leftPlinth.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 28, cornerHeight: 28, transform: nil))
    ctx.strokePath()

    // Tiny micro-label above left plinth
    drawCenteredText("APP BUNDLE", centerX: leftCenter.x, y: leftPlinth.minY - 22, font: monoFont(8.5, weight: .semibold), color: tertiaryInk)

    // 6. Right Drop Target (`Applications` symlink rests centered at rightCenter)
    let rightTarget = CGRect(
        x: rightCenter.x - plinthSize * 0.5,
        y: rightCenter.y - plinthSize * 0.5,
        width: plinthSize,
        height: plinthSize
    )
    let targetPath = CGPath(roundedRect: rightTarget, cornerWidth: 28, cornerHeight: 28, transform: nil)
    ctx.setFillColor((isDark ? rgb(0xFFFFFF, 0.028) : rgb(0xFFFFFF, 0.55)).cgColor)
    ctx.addPath(targetPath)
    ctx.fillPath()

    ctx.saveGState()
    ctx.setStrokeColor((isDark ? rgb(0xFFFFFF, 0.22) : rgb(0x111214, 0.22)).cgColor)
    ctx.setLineWidth(1.2)
    ctx.setLineDash(phase: 0, lengths: [5.5, 4.5])
    ctx.addPath(CGPath(roundedRect: rightTarget.insetBy(dx: 0.6, dy: 0.6), cornerWidth: 28, cornerHeight: 28, transform: nil))
    ctx.strokePath()
    ctx.restoreGState()

    // 4 Nothing Signal Red Registration Corner L-Brackets around drop target
    let bracketRect = rightTarget.insetBy(dx: -7, dy: -7)
    let arm: CGFloat = 12
    ctx.saveGState()
    ctx.setStrokeColor(signalRed.cgColor)
    ctx.setLineWidth(2.0)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    let corners: [(CGPoint, CGFloat, CGFloat)] = [
        (CGPoint(x: bracketRect.minX, y: bracketRect.minY),  1,  1),
        (CGPoint(x: bracketRect.maxX, y: bracketRect.minY), -1,  1),
        (CGPoint(x: bracketRect.minX, y: bracketRect.maxY),  1, -1),
        (CGPoint(x: bracketRect.maxX, y: bracketRect.maxY), -1, -1)
    ]
    for (pt, sx, sy) in corners {
        ctx.beginPath()
        ctx.move(to: CGPoint(x: pt.x + sx * arm, y: pt.y))
        ctx.addLine(to: pt)
        ctx.addLine(to: CGPoint(x: pt.x, y: pt.y + sy * arm))
        ctx.strokePath()
    }
    ctx.restoreGState()

    drawCenteredText("DROP HERE", centerX: rightCenter.x, y: rightTarget.minY - 22, font: monoFont(8.5, weight: .bold), color: signalRed)

    // 7. Center Nothing Dot-Matrix Flow Arrow + Drag Instructions
    let midX = w * 0.5
    let arrowY = leftCenter.y

    let dotSpecs: [(CGFloat, CGFloat, NSColor, Bool)] = [
        (midX - 42, 2.0, primaryInk.withAlphaComponent(0.22), false),
        (midX - 28, 2.3, primaryInk.withAlphaComponent(0.42), false),
        (midX - 13, 2.7, primaryInk.withAlphaComponent(0.72), false),
        (midX + 3,  3.3, signalRed, true)
    ]
    for (dx, r, col, glow) in dotSpecs {
        if glow {
            ctx.setFillColor(signalRed.withAlphaComponent(0.28).cgColor)
            ctx.fillEllipse(in: CGRect(x: dx - r * 2.2, y: arrowY - r * 2.2, width: r * 4.4, height: r * 4.4))
        }
        ctx.setFillColor(col.cgColor)
        ctx.fillEllipse(in: CGRect(x: dx - r, y: arrowY - r, width: r * 2, height: r * 2))
    }

    // Crisp geometric chevron `›` right of the red LED dot
    ctx.saveGState()
    ctx.setStrokeColor(primaryInk.cgColor)
    ctx.setLineWidth(2.4)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.beginPath()
    ctx.move(to: CGPoint(x: midX + 22, y: arrowY - 9.5))
    ctx.addLine(to: CGPoint(x: midX + 32, y: arrowY))
    ctx.addLine(to: CGPoint(x: midX + 22, y: arrowY + 9.5))
    ctx.strokePath()

    ctx.setStrokeColor(primaryInk.withAlphaComponent(0.38).cgColor)
    ctx.setLineWidth(1.8)
    ctx.beginPath()
    ctx.move(to: CGPoint(x: midX + 32, y: arrowY - 7.5))
    ctx.addLine(to: CGPoint(x: midX + 40, y: arrowY))
    ctx.addLine(to: CGPoint(x: midX + 32, y: arrowY + 7.5))
    ctx.strokePath()
    ctx.restoreGState()

    drawCenteredText("拖入右侧安装", centerX: midX, y: arrowY + 26, font: roundedFont(11.4, weight: .semibold), color: primaryInk)
    drawCenteredText("DRAG TO APPLICATIONS", centerX: midX, y: arrowY + 44, font: monoFont(8.1, weight: .medium), color: tertiaryInk)

    // 8. Bottom 3-Step Onboarding Strip (generously clear of Finder icon captions at y ~ 256-274)
    ctx.saveGState()
    ctx.setStrokeColor(dividerCol.cgColor)
    ctx.setLineWidth(0.85)
    ctx.setLineDash(phase: 0, lengths: [3, 3])
    ctx.move(to: CGPoint(x: 34, y: 318))
    ctx.addLine(to: CGPoint(x: w - 34, y: 318))
    ctx.strokePath()
    ctx.restoreGState()

    let footerRect = CGRect(x: 34, y: 332, width: w - 68, height: 38)
    ctx.setFillColor(tileFill.cgColor)
    ctx.addPath(CGPath(roundedRect: footerRect, cornerWidth: 13, cornerHeight: 13, transform: nil))
    ctx.fillPath()
    ctx.setStrokeColor(tileBorder.cgColor)
    ctx.setLineWidth(0.8)
    ctx.addPath(CGPath(roundedRect: footerRect.insetBy(dx: 0.4, dy: 0.4), cornerWidth: 13, cornerHeight: 13, transform: nil))
    ctx.strokePath()

    let steps: [(String, String, Bool)] = [
        ("01", "拖入 Applications", true),
        ("02", "启动 Bio.app", false),
        ("03", "右上角菜单栏常驻 · ~0.04% IDLE", false)
    ]
    let numFont = monoFont(8.8, weight: .bold)
    let txtFont = roundedFont(10.0, weight: .medium)
    let itemWidths = steps.map { st in
        24.0 + 7.5 + (st.1 as NSString).size(withAttributes: [.font: txtFont]).width
    }
    let totalItemsW = itemWidths.reduce(0, +)
    let innerPad: CGFloat = 20
    let gap = max(16.0, (footerRect.width - innerPad * 2 - totalItemsW) / CGFloat(max(1, steps.count - 1)))
    var curX = footerRect.minX + innerPad
    for (i, st) in steps.enumerated() {
        let pill = CGRect(x: curX, y: footerRect.midY - 9.5, width: 24, height: 19)
        ctx.setFillColor((st.2 ? signalRed : (isDark ? rgb(0xFFFFFF, 0.11) : rgb(0x111214, 0.09))).cgColor)
        ctx.addPath(CGPath(roundedRect: pill, cornerWidth: 6.5, cornerHeight: 6.5, transform: nil))
        ctx.fillPath()
        drawCenteredText(st.0, centerX: pill.midX, y: pill.minY + 3.8, font: numFont, color: st.2 ? NSColor.white : primaryInk)
        drawText(st.1, at: CGPoint(x: pill.maxX + 7.5, y: footerRect.midY - 6.8), font: txtFont, color: st.2 ? primaryInk : secondaryInk)
        curX += itemWidths[i] + gap
    }
}

func makeBackgroundRep(scale: Int) -> NSBitmapImageRep {
    let pxW = Int(canvasW) * scale
    let pxH = Int(canvasH) * scale
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pxW,
        pixelsHigh: pxH,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: canvasW, height: canvasH)
    NSGraphicsContext.saveGraphicsState()
    let gctx = NSGraphicsContext(bitmapImageRep: rep)!
    let ctx = gctx.cgContext
    ctx.setShouldAntialias(true)
    ctx.setAllowsAntialiasing(true)
    ctx.interpolationQuality = .high
    // Flip to top-down logical points so every coordinate aligns 1:1 with Finder
    ctx.translateBy(x: 0, y: canvasH)
    ctx.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
    drawDMGBackground(in: ctx, width: canvasW, height: canvasH)
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let rep1x = makeBackgroundRep(scale: 1)
let rep2x = makeBackgroundRep(scale: 2)
guard let tiffData = NSBitmapImageRep.tiffRepresentationOfImageReps(in: [rep1x, rep2x], using: .lzw, factor: 0) else {
    fputs("Failed to encode multi-resolution Retina TIFF\n", stderr)
    exit(1)
}
try! tiffData.write(to: URL(fileURLWithPath: tiffOutPath))

// Optional: render a full realistic macOS Finder Window Preview PNG using the real Bio App Logo & real /Applications folder icon!
if !previewOutPath.isEmpty {
    let titleH: CGFloat = 34
    let pad: CGFloat = 28
    let totalW = canvasW + pad * 2
    let totalH = canvasH + titleH + pad * 2

    let outRep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: Int(totalW) * 2,
        pixelsHigh: Int(totalH) * 2,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    outRep.size = NSSize(width: totalW, height: totalH)

    NSGraphicsContext.saveGraphicsState()
    let gctx = NSGraphicsContext(bitmapImageRep: outRep)!
    let ctx = gctx.cgContext
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    ctx.setShouldAntialias(true)
    ctx.setAllowsAntialiasing(true)
    ctx.interpolationQuality = .high
    ctx.translateBy(x: 0, y: totalH)
    ctx.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)

    // Preview backdrop
    let wallColors: [CGColor] = isDark
        ? [rgb(0x060709).cgColor, rgb(0x13161D).cgColor]
        : [rgb(0xD8DCE4).cgColor, rgb(0xE8EBF0).cgColor]
    if let grad = CGGradient(colorsSpace: cs, colors: wallColors as CFArray, locations: [0, 1]) {
        ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: totalW, y: totalH), options: [])
    }

    // Finder window outer shadow
    let winRect = CGRect(x: pad, y: pad, width: canvasW, height: canvasH + titleH)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 12), blur: 28, color: rgb(0x000000, isDark ? 0.65 : 0.25).cgColor)
    ctx.setFillColor((isDark ? rgb(0x14161B) : rgb(0xECEEF2)).cgColor)
    ctx.addPath(CGPath(roundedRect: winRect, cornerWidth: 14, cornerHeight: 14, transform: nil))
    ctx.fillPath()
    ctx.restoreGState()

    // Clip inside Finder window
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: winRect, cornerWidth: 14, cornerHeight: 14, transform: nil))
    ctx.clip()

    // macOS Titlebar
    let titleRect = CGRect(x: winRect.minX, y: winRect.minY, width: canvasW, height: titleH)
    ctx.setFillColor((isDark ? rgb(0x1B1E24) : rgb(0xEBECEF)).cgColor)
    ctx.fill(titleRect)
    ctx.setFillColor((isDark ? rgb(0xFFFFFF, 0.08) : rgb(0x000000, 0.08)).cgColor)
    ctx.fill(CGRect(x: winRect.minX, y: titleRect.maxY - 0.8, width: canvasW, height: 0.8))

    // Traffic lights
    let lights: [(CGFloat, UInt32)] = [(18, 0xFF5F57), (38, 0xFEBC2E), (58, 0x28C840)]
    for (lx, hex) in lights {
        ctx.setFillColor(rgb(hex).cgColor)
        ctx.fillEllipse(in: CGRect(x: winRect.minX + lx - 6, y: titleRect.midY - 6, width: 12, height: 12))
    }
    drawCenteredText(
        "Bio",
        centerX: winRect.midX,
        y: titleRect.minY + 9,
        font: NSFont.systemFont(ofSize: 12.5, weight: .semibold),
        color: isDark ? rgb(0xF4F5F7, 0.88) : rgb(0x1A1C20, 0.86)
    )

    // DMG canvas body
    ctx.saveGState()
    ctx.translateBy(x: winRect.minX, y: titleRect.maxY)
    drawDMGBackground(in: ctx, width: canvasW, height: canvasH)

    // Real Bio S3-B App Logo at Finder leftCenter (96×96 icon)
    let iconSize: CGFloat = 96
    let bioRect = CGRect(x: leftCenter.x - iconSize * 0.5, y: leftCenter.y - iconSize * 0.5, width: iconSize, height: iconSize)
    if let img = NSImage(contentsOfFile: brandIconPath) {
        img.draw(in: bioRect, from: .zero, operation: .sourceOver, fraction: 1.0, respectFlipped: true, hints: nil)
    }

    // Real macOS /Applications folder icon at Finder rightCenter (96×96 icon)
    let appsIcon = NSWorkspace.shared.icon(forFile: "/Applications")
    let appsRect = CGRect(x: rightCenter.x - iconSize * 0.5, y: rightCenter.y - iconSize * 0.5, width: iconSize, height: iconSize)
    appsIcon.draw(in: appsRect, from: .zero, operation: .sourceOver, fraction: 1.0, respectFlipped: true, hints: nil)

    // Simulated native macOS Finder icon labels cleanly below plinths
    let labelFont = NSFont.systemFont(ofSize: 12.0, weight: .medium)
    let labelColor = isDark ? rgb(0xF4F5F7, 0.92) : rgb(0x111214, 0.90)
    drawCenteredText("Bio.app", centerX: leftCenter.x, y: leftCenter.y + 72, font: labelFont, color: labelColor)
    drawCenteredText("Applications", centerX: rightCenter.x, y: rightCenter.y + 72, font: labelFont, color: labelColor)

    ctx.restoreGState()
    ctx.restoreGState()

    // Window outer hairline rim
    ctx.setStrokeColor((isDark ? rgb(0xFFFFFF, 0.14) : rgb(0x000000, 0.14)).cgColor)
    ctx.setLineWidth(1.0)
    ctx.addPath(CGPath(roundedRect: winRect.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 14, cornerHeight: 14, transform: nil))
    ctx.strokePath()

    NSGraphicsContext.restoreGraphicsState()
    if let png = outRep.representation(using: .png, properties: [:]) {
        let outURL = URL(fileURLWithPath: previewOutPath)
        try? FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try! png.write(to: outURL)
    }
}
SWIFT_DMG_ART

echo "==> [3/6] Preparing staging payload..."
mkdir -p "${STAGE_DIR}/.background"
cp -R "${APP_BUNDLE}" "${STAGE_DIR}/${APP_NAME}.app"
ln -s /Applications "${STAGE_DIR}/Applications"
cp "${BG_TIFF}" "${STAGE_DIR}/.background/dmg_bg.tiff"

echo "==> [4/6] Creating temporary writable disk image..."
hdiutil create \
    -srcfolder "${STAGE_DIR}" \
    -volname "${VOL_NAME}" \
    -fs HFS+ \
    -fsargs "-c c=64,a=16,e=16" \
    -format UDRW \
    -size 48m \
    "${TEMP_DMG}" >/dev/null

ATTACH_OUT="$(hdiutil attach -readwrite -noverify -noautoopen "${TEMP_DMG}")"
MOUNT_DEV="$(echo "${ATTACH_OUT}" | awk '/^\/dev\// {print $1; exit}')"
MOUNT_DIR="$(echo "${ATTACH_OUT}" | sed -n 's/^.*\(\/Volumes\/.*\)$/\1/p' | head -n 1)"

if [[ -z "${MOUNT_DIR}" || ! -d "${MOUNT_DIR}" ]]; then
    echo "Failed to mount temporary DMG cleanly." >&2
    exit 1
fi
ACTUAL_VOL_NAME="$(basename "${MOUNT_DIR}")"
echo "    Mounted at: ${MOUNT_DIR} (${MOUNT_DEV})"

echo "==> [5/6] Configuring Finder DMG window geometry & Retina backdrop (.DS_Store)..."
if osascript <<EOF
tell application "Finder"
    tell disk "${ACTUAL_VOL_NAME}"
        open
        delay 0.8
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {200, 140, 860, 568}
        set theViewOptions to the icon view options of container window
        set arrangement of theViewOptions to not arranged
        set icon size of theViewOptions to 96
        set text size of theViewOptions to 12
        set background picture of theViewOptions to file ".background:dmg_bg.tiff"
        set position of item "${APP_NAME}.app" of container window to {185, 186}
        set position of item "Applications" of container window to {475, 186}
        update without registering applications
        delay 1.2
        close
    end tell
end tell
EOF
then
    echo "    Finder .DS_Store layout applied cleanly!"
else
    echo "    [WARN] Finder AppleScript layout was skipped (Automation permission or headless session)." >&2
    echo "           The DMG payload and .background/dmg_bg.tiff are still valid." >&2
fi

# Install custom Bio volume icon AFTER Finder layout so it is always preserved in the compressed DMG
if [[ -f "${APP_BUNDLE}/Contents/Resources/AppIcon.icns" ]]; then
    cp "${APP_BUNDLE}/Contents/Resources/AppIcon.icns" "${MOUNT_DIR}/.VolumeIcon.icns"
    if command -v SetFile >/dev/null 2>&1; then
        SetFile -a C "${MOUNT_DIR}" || true
        SetFile -a V "${MOUNT_DIR}/.VolumeIcon.icns" || true
    fi
fi

chmod -Rf go-w "${MOUNT_DIR}" 2>/dev/null || true
sync
sleep 1

hdiutil detach "${MOUNT_DEV}" -quiet
MOUNT_DEV=""

echo "==> [6/6] Compressing final read-only DMG (${FINAL_DMG})..."
rm -f "${FINAL_DMG}"
hdiutil convert "${TEMP_DMG}" \
    -format UDZO \
    -imagekey zlib-level=9 \
    -o "${FINAL_DMG}" >/dev/null

SIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
if [[ "${SIGN_IDENTITY}" != "-" ]]; then
    echo "    Signing DMG with Developer ID (${SIGN_IDENTITY})..."
    codesign --force --timestamp --sign "${SIGN_IDENTITY}" "${FINAL_DMG}"
    codesign --verify --verbose=2 "${FINAL_DMG}"
fi

echo ""
echo "Done! macOS Installer DMG ready at:"
echo "  ${FINAL_DMG}"
ls -lh "${FINAL_DMG}"
