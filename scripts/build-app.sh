#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
PRODUCT_NAME="Bio"
APP_NAME="Bio"
DIST_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

echo "==> [1/4] Building ${APP_NAME} (Release)..."
cd "${ROOT_DIR}"
ICON_WORK_DIR="$(mktemp -d)"
trap 'rm -rf "${ICON_WORK_DIR}"' EXIT
SIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
if [[ "$SIGN_IDENTITY" != "-" ]]; then
    sparkle="$ICON_WORK_DIR/Sparkle"
    "$SCRIPT_DIR/sparkle.sh" "$sparkle"
    swift build -c release --product "$PRODUCT_NAME" \
        -Xswiftc -DBIO_SPARKLE -Xswiftc "-F$sparkle" \
        -Xlinker "-F$sparkle" -Xlinker -rpath -Xlinker "@executable_path/../Frameworks"
else
    swift build -c release --product "$PRODUCT_NAME"
fi
BIN_PATH="$(swift build -c release --show-bin-path)/${PRODUCT_NAME}"

echo "==> [2/4] Generating Bio S3-B Swiss Negative-Space AppIcon (.icns)..."
ICONSET_DIR="${ICON_WORK_DIR}/AppIcon.iconset"
mkdir -p "${ICONSET_DIR}"

MASCOT_DIR="${ROOT_DIR}/Resources/Mascot"

swift - "${ICONSET_DIR}" <<'SWIFT_ICON'
import AppKit
import CoreGraphics
import Foundation

let iconsetPath = CommandLine.arguments[1]
let sizes: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png")
]

func makeColor(_ hex: UInt32, _ a: CGFloat = 1.0) -> CGColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
        green: CGFloat((hex >> 8) & 0xFF) / 255.0,
        blue: CGFloat(hex & 0xFF) / 255.0,
        alpha: a
    ).cgColor
}

func circleIntersections(_ c1: CGPoint, _ r1: CGFloat, _ c2: CGPoint, _ r2: CGFloat) -> [CGPoint] {
    let dx = c2.x - c1.x
    let dy = c2.y - c1.y
    let d = hypot(dx, dy)
    guard d > 1e-6, d <= r1 + r2 + 1e-6, d >= abs(r1 - r2) - 1e-6 else { return [] }
    let a = (r1 * r1 - r2 * r2 + d * d) / (2 * d)
    let h = sqrt(max(0, r1 * r1 - a * a))
    let mx = c1.x + a * dx / d
    let my = c1.y + a * dy / d
    let rx = -dy * (h / d)
    let ry =  dx * (h / d)
    return [CGPoint(x: mx + rx, y: my + ry), CGPoint(x: mx - rx, y: my - ry)]
}

func ang(_ from: CGPoint, _ to: CGPoint) -> CGFloat {
    atan2(to.y - from.y, to.x - from.x)
}

/// Renders Bio S3-B (Open Portal Dark + 4.8% Nothing micro-dot grid) natively at exact target pixel size.
func renderBioS3BIcon(pixelSize: Int) -> Data {
    let s = CGFloat(pixelSize)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: pixelSize * 4,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.setShouldAntialias(true)
    ctx.setAllowsAntialiasing(true)
    ctx.interpolationQuality = .high

    let inset = s * 0.08
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let w = rect.width
    let r = w * 0.225
    let sqPath = CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)

    // 1. Authentic macOS ambient drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.018), blur: s * 0.042, color: makeColor(0x000000, 0.44))
    ctx.setFillColor(makeColor(0x0F1116))
    ctx.addPath(sqPath)
    ctx.fillPath()
    ctx.restoreGState()

    // 2. Clip inside squircle
    ctx.saveGState()
    ctx.addPath(sqPath)
    ctx.clip()

    let bgGrad = CGGradient(
        colorsSpace: cs,
        colors: [makeColor(0x1B1E26), makeColor(0x0C0E12)] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawLinearGradient(bgGrad, start: CGPoint(x: rect.midX, y: rect.maxY), end: CGPoint(x: rect.midX, y: rect.minY), options: [])

    let centerSpot = CGGradient(
        colorsSpace: cs,
        colors: [makeColor(0xFFFFFF, 0.055), makeColor(0xFFFFFF, 0.0)] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawRadialGradient(
        centerSpot,
        startCenter: CGPoint(x: rect.midX, y: rect.midY + rect.height * 0.08),
        startRadius: 0,
        endCenter: CGPoint(x: rect.midX, y: rect.midY + rect.height * 0.08),
        endRadius: w * 0.58,
        options: []
    )

    // Render subtle Nothing micro-dot grid only at 128px+ to prevent subpixel moiré at 16/32/64px
    if pixelSize >= 128 {
        ctx.setFillColor(makeColor(0xFFFFFF, 0.048))
        let step = w / 16.0
        let dr = max(0.55, s * 0.0036)
        for ix in 1 ..< 16 {
            for iy in 1 ..< 16 {
                let px = rect.minX + CGFloat(ix) * step
                let py = rect.minY + CGFloat(iy) * step
                ctx.fillEllipse(in: CGRect(x: px - dr, y: py - dr, width: dr * 2, height: dr * 2))
            }
        }
    }

    // Build exact G1-tangent-continuous S3-B Open Portal bear path
    let cx = rect.midX
    let bodyC = CGPoint(x: cx, y: rect.midY - w * 0.018)
    let R = w * 0.328
    let earAng: CGFloat = 46.0 * .pi / 180.0
    let earD = w * 0.305
    let rEar = w * 0.096
    let rEarC = CGPoint(x: bodyC.x + cos(earAng) * earD, y: bodyC.y + sin(earAng) * earD)
    let lEarC = CGPoint(x: bodyC.x - cos(earAng) * earD, y: bodyC.y + sin(earAng) * earD)

    let fInR = w * 0.038
    let rFilletIn = circleIntersections(bodyC, R + fInR, rEarC, rEar + fInR).sorted(by: { $0.y > $1.y }).first!
    let fOutR = w * 0.032
    let rFilletOut = circleIntersections(bodyC, R + fOutR, rEarC, rEar + fOutR).sorted(by: { $0.y < $1.y }).first!

    let dotC = CGPoint(x: cx, y: bodyC.y - w * 0.224)
    let cradleR = w * 0.126
    let tipR = w * 0.038
    let dotR = w * 0.080
    let rTipC = circleIntersections(bodyC, R - tipR, dotC, cradleR + tipR).sorted(by: { $0.x > $1.x }).first!
    let lTipC = CGPoint(x: 2 * cx - rTipC.x, y: rTipC.y)
    let lFilletIn  = CGPoint(x: 2 * cx - rFilletIn.x,  y: rFilletIn.y)
    let lFilletOut = CGPoint(x: 2 * cx - rFilletOut.x, y: rFilletOut.y)

    let bearPath = CGMutablePath()
    bearPath.addArc(center: bodyC, radius: R, startAngle: ang(bodyC, lFilletIn), endAngle: ang(bodyC, rFilletIn), clockwise: true)
    bearPath.addArc(center: rFilletIn, radius: fInR, startAngle: ang(rFilletIn, bodyC), endAngle: ang(rFilletIn, rEarC), clockwise: false)
    bearPath.addArc(center: rEarC, radius: rEar, startAngle: ang(rEarC, rFilletIn), endAngle: ang(rEarC, rFilletOut), clockwise: true)
    bearPath.addArc(center: rFilletOut, radius: fOutR, startAngle: ang(rFilletOut, rEarC), endAngle: ang(rFilletOut, bodyC), clockwise: false)
    bearPath.addArc(center: bodyC, radius: R, startAngle: ang(bodyC, rFilletOut), endAngle: ang(bodyC, rTipC), clockwise: true)
    bearPath.addArc(center: rTipC, radius: tipR, startAngle: ang(bodyC, rTipC), endAngle: ang(rTipC, dotC), clockwise: true)
    bearPath.addArc(center: dotC, radius: cradleR, startAngle: ang(dotC, rTipC), endAngle: ang(dotC, lTipC), clockwise: false)
    bearPath.addArc(center: lTipC, radius: tipR, startAngle: ang(lTipC, dotC), endAngle: ang(bodyC, lTipC), clockwise: true)
    bearPath.addArc(center: bodyC, radius: R, startAngle: ang(bodyC, lTipC), endAngle: ang(bodyC, lFilletOut), clockwise: true)
    bearPath.addArc(center: lFilletOut, radius: fOutR, startAngle: ang(lFilletOut, bodyC), endAngle: ang(lFilletOut, lEarC), clockwise: false)
    bearPath.addArc(center: lEarC, radius: rEar, startAngle: ang(lEarC, lFilletOut), endAngle: ang(lEarC, lFilletIn), clockwise: true)
    bearPath.addArc(center: lFilletIn, radius: fInR, startAngle: ang(lFilletIn, lEarC), endAngle: ang(lFilletIn, bodyC), clockwise: false)
    bearPath.closeSubpath()

    // Subtle crimson aura inside negative-space arch
    let bgRedHalo = CGGradient(
        colorsSpace: cs,
        colors: [makeColor(0xFF2E38, 0.42), makeColor(0xFF2E38, 0.0)] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawRadialGradient(bgRedHalo, startCenter: dotC, startRadius: dotR * 0.4, endCenter: dotC, endRadius: dotR * 2.45, options: [])

    // Bear drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.015), blur: s * 0.036, color: makeColor(0x000000, 0.54))
    ctx.setFillColor(makeColor(0xFFFFFF))
    ctx.addPath(bearPath)
    ctx.fillPath()
    ctx.restoreGState()

    // Porcelain snow-to-pearl gradient fill + top bevel + inner crimson bounce
    ctx.saveGState()
    ctx.addPath(bearPath)
    ctx.clip()

    let bearGrad = CGGradient(
        colorsSpace: cs,
        colors: [makeColor(0xFFFFFF), makeColor(0xF5F7FA), makeColor(0xE4E8F0)] as CFArray,
        locations: [0.0, 0.58, 1.0]
    )!
    ctx.drawLinearGradient(
        bearGrad,
        start: CGPoint(x: bodyC.x, y: bodyC.y + w * (0.328 + 0.096)),
        end: CGPoint(x: bodyC.x, y: bodyC.y - w * 0.328),
        options: []
    )

    let innerBounce = CGGradient(
        colorsSpace: cs,
        colors: [makeColor(0xFF2E38, 0.22), makeColor(0xFF2E38, 0.0)] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawRadialGradient(innerBounce, startCenter: dotC, startRadius: cradleR * 0.88, endCenter: dotC, endRadius: cradleR * 1.58, options: [])

    if pixelSize >= 64 {
        let bevelShift = max(0.8, s * 0.0031)
        let bevelW = max(1.0, s * 0.0041)
        ctx.saveGState()
        ctx.translateBy(x: 0, y: -bevelShift)
        ctx.setStrokeColor(makeColor(0xFFFFFF, 0.94))
        ctx.setLineWidth(bevelW)
        ctx.addPath(bearPath)
        ctx.strokePath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.translateBy(x: 0, y: bevelShift * 0.75)
        ctx.setStrokeColor(makeColor(0x8896AE, 0.22))
        ctx.setLineWidth(bevelW * 0.72)
        ctx.addPath(bearPath)
        ctx.strokePath()
        ctx.restoreGState()
    }
    ctx.restoreGState()

    // Smiling eyes (^ ^) + crisp oval nose (optically boosted stroke at <=32px for razor clarity)
    let faceInk = makeColor(0x13151B)
    let eyeY = bodyC.y + w * 0.096
    let eyeDx = w * 0.124
    let eyeSpan = w * 0.045
    let eyeArch = w * 0.031
    let eyeStroke = max(pixelSize <= 32 ? 1.15 : 0.0, s * 0.0170)

    ctx.setStrokeColor(faceInk)
    ctx.setLineWidth(eyeStroke)
    ctx.setLineCap(.round)
    for sign in [-1.0, 1.0] as [CGFloat] {
        let ex = bodyC.x + sign * eyeDx
        ctx.beginPath()
        ctx.move(to: CGPoint(x: ex - eyeSpan, y: eyeY - eyeArch * 0.16))
        ctx.addQuadCurve(
            to: CGPoint(x: ex + eyeSpan, y: eyeY - eyeArch * 0.16),
            control: CGPoint(x: ex, y: eyeY + eyeArch * 1.18)
        )
        ctx.strokePath()
    }

    let noseW = w * 0.078
    let noseH = w * 0.052
    let noseRect = CGRect(x: bodyC.x - noseW * 0.5, y: bodyC.y + w * 0.026 - noseH * 0.5, width: noseW, height: noseH)
    ctx.setFillColor(faceInk)
    ctx.fillEllipse(in: noseRect)
    if pixelSize >= 64 {
        ctx.setFillColor(makeColor(0xFFFFFF, 0.26))
        ctx.fillEllipse(in: CGRect(x: noseRect.midX - noseW * 0.22, y: noseRect.maxY - noseH * 0.34, width: noseW * 0.36, height: noseH * 0.19))
    }

    // Signature Matte-Luminous Nothing Signal Red LED Core Dot
    let dotRect = CGRect(x: dotC.x - dotR, y: dotC.y - dotR, width: dotR * 2, height: dotR * 2)
    ctx.saveGState()
    ctx.addEllipse(in: dotRect)
    ctx.clip()
    let dotGrad = CGGradient(
        colorsSpace: cs,
        colors: [makeColor(0xFF424C), makeColor(0xFF2834), makeColor(0xD2131D)] as CFArray,
        locations: [0.0, 0.52, 1.0]
    )!
    ctx.drawLinearGradient(dotGrad, start: CGPoint(x: dotC.x, y: dotRect.maxY), end: CGPoint(x: dotC.x, y: dotRect.minY), options: [])
    let ledCore = CGGradient(
        colorsSpace: cs,
        colors: [makeColor(0xFF6B73, 0.35), makeColor(0xFF2E38, 0.0)] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawRadialGradient(ledCore, startCenter: CGPoint(x: dotC.x, y: dotC.y + dotR * 0.12), startRadius: 0, endCenter: dotC, endRadius: dotR * 0.85, options: [])
    ctx.restoreGState()

    if pixelSize >= 64 {
        let lw = max(0.6, s * 0.0016)
        ctx.setStrokeColor(makeColor(0xFFFFFF, 0.20))
        ctx.setLineWidth(lw)
        ctx.strokeEllipse(in: dotRect.insetBy(dx: lw * 0.5, dy: lw * 0.5))
    }

    // Subtle top Liquid Glass sheen
    let sheen = CGGradient(
        colorsSpace: cs,
        colors: [makeColor(0xFFFFFF, 0.075), makeColor(0xFFFFFF, 0.0)] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawLinearGradient(sheen, start: CGPoint(x: rect.midX, y: rect.maxY), end: CGPoint(x: rect.midX, y: rect.midY + rect.height * 0.14), options: [])
    ctx.restoreGState()

    // 3. Directional specular inner squircle rim
    ctx.saveGState()
    let rimInset = max(0.5, s * 0.0035)
    let rimRect = rect.insetBy(dx: rimInset, dy: rimInset)
    let rimPath = CGPath(roundedRect: rimRect, cornerWidth: max(1, r - rimInset * 0.6), cornerHeight: max(1, r - rimInset * 0.6), transform: nil)
    ctx.addPath(rimPath)
    ctx.setLineWidth(max(0.8, s * 0.0075))
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    let rimGrad = CGGradient(
        colorsSpace: cs,
        colors: [makeColor(0xFFFFFF, 0.24), makeColor(0xFFFFFF, 0.09), makeColor(0xFFFFFF, 0.04)] as CFArray,
        locations: [0.0, 0.45, 1.0]
    )!
    ctx.drawLinearGradient(rimGrad, start: CGPoint(x: rect.midX, y: rect.maxY), end: CGPoint(x: rect.midX, y: rect.minY), options: [])
    ctx.restoreGState()

    let cg = ctx.makeImage()!
    let rep = NSBitmapImageRep(cgImage: cg)
    return rep.representation(using: .png, properties: [:])!
}

for (px, filename) in sizes {
    let data = renderBioS3BIcon(pixelSize: px)
    let url = URL(fileURLWithPath: iconsetPath).appendingPathComponent(filename)
    try! data.write(to: url)
}
SWIFT_ICON

echo "==> [3/4] Assembling ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}/Mascot"

cp "${BIN_PATH}" "${MACOS_DIR}/${APP_NAME}"
chmod +x "${MACOS_DIR}/${APP_NAME}"

if [ -d "${MASCOT_DIR}" ]; then
    cp "${MASCOT_DIR}"/bear_{chill,working,busy,hot}.png "${RESOURCES_DIR}/Mascot/"
fi

BRAND_ICON="${ROOT_DIR}/Resources/Brand/BioAppIcon.png"
if [ -f "${BRAND_ICON}" ]; then
    mkdir -p "${RESOURCES_DIR}/Brand"
    cp "${BRAND_ICON}" "${RESOURCES_DIR}/Brand/BioAppIcon.png"
fi

# Precompile the Metal kernel that generates the cached blink poses.
METAL_SRC="${ROOT_DIR}/Sources/Bio/Shaders/SpatialKuma.metal"
if [ -f "${METAL_SRC}" ]; then
    echo "    Compiling SpatialKuma.metallib..."
    xcrun -sdk macosx metal -c "${METAL_SRC}" -o "${ICON_WORK_DIR}/SpatialKuma.air"
    xcrun -sdk macosx metallib "${ICON_WORK_DIR}/SpatialKuma.air" -o "${RESOURCES_DIR}/SpatialKuma.metallib"
fi

iconutil -c icns "${ICONSET_DIR}" -o "${RESOURCES_DIR}/AppIcon.icns"

cat > "${CONTENTS_DIR}/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleLocalizations</key>
    <array>
        <string>en</string>
    </array>
    <key>CFBundleDisplayName</key>
    <string>Bio</string>
    <key>CFBundleExecutable</key>
    <string>Bio</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.bio.monitor</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Bio</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.5</string>
    <key>CFBundleVersion</key>
    <string>6</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
</dict>
</plist>
PLIST

plist="$CONTENTS_DIR/Info.plist"
if [[ "$SIGN_IDENTITY" != "-" ]]; then
    # Only distribution builds can update. The private key stays in Keychain.
    plutil -insert SUFeedURL -string 'https://github.com/xnmeet/Bio/releases/latest/download/appcast.xml' "$plist"
    plutil -insert SUPublicEDKey -string 'YItp7MHNhj67OQyVq8YQqOjwYEoc7ScvkbDCQQFi5H0=' "$plist"
    plutil -insert SURequireSignedFeed -bool true "$plist"
    plutil -insert SURequireFeedBundleIdentifier -bool true "$plist"
    plutil -insert SUVerifyUpdateBeforeExtraction -bool true "$plist"
    plutil -insert SUEnableAutomaticChecks -bool true "$plist"
    plutil -insert SUScheduledCheckInterval -integer 86400 "$plist"
    plutil -insert SUAutomaticallyUpdate -bool false "$plist"
    plutil -insert SUAllowsAutomaticUpdates -bool false "$plist"
    plutil -insert SUEnableSystemProfiling -bool false "$plist"

    framework="$CONTENTS_DIR/Frameworks/Sparkle.framework"
    mkdir -p "$CONTENTS_DIR/Frameworks"
    ditto "$sparkle/Sparkle.framework" "$framework"
    cp "$sparkle/LICENSE" "$RESOURCES_DIR/Sparkle-LICENSE.txt"
    # Build-time headers and modules are not needed by the shipped framework.
    rm -rf "$framework"/{Headers,PrivateHeaders,Modules} "$framework/Versions/B"/{Headers,PrivateHeaders,Modules}
fi
plutil -lint "$plist"
xattr -cr "${APP_BUNDLE}"
if [[ "$SIGN_IDENTITY" == "-" ]]; then
    echo "==> [4/4] Applying ad-hoc signature..."
    codesign --force --sign - "$APP_BUNDLE"
else
    echo "==> [4/4] Signing Sparkle helpers and Bio with Developer ID..."
    sign_code() {
        codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$1"
    }
    components="$framework/Versions/B"
    for service in "$components"/XPCServices/*.xpc; do sign_code "$service"; done
    sign_code "$components/Autoupdate"
    sign_code "$components/Updater.app"
    sign_code "$framework"
    sign_code "$APP_BUNDLE"
    otool -L "$MACOS_DIR/$APP_NAME" | grep -F '@rpath/Sparkle.framework/'
fi
codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"
echo "App bundle ready at $APP_BUNDLE"
