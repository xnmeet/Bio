import AppKit
import BioCore
import Metal
import QuartzCore

/// Keep the original artwork on a composited layer. Only an explicit gesture,
/// a change in workload or a blink needs an animation. No display timer.
@MainActor
final class MetalSpatialKumaView: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private let sprite = CALayer()
    private let floorShadow = CAShapeLayer()
    private var currentMood: BearMoodState = .chill
    private var isDark = true
    private var isActive = false
    private var blinkTask: Task<Void, Never>?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        floorShadow.fillColor = NSColor.black.cgColor
        floorShadow.opacity = 0.30
        layer?.addSublayer(floorShadow)
        sprite.contentsScale = 2
        layer?.addSublayer(sprite)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    private var shadowRect: CGRect {
        CGRect(x: bounds.midX - 24, y: bounds.maxY - 12, width: 48, height: 9)
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        floorShadow.frame = bounds
        floorShadow.path = CGPath(ellipseIn: shadowRect, transform: nil)
        sprite.bounds = CGRect(origin: .zero, size: bounds.insetBy(dx: 5, dy: 5).size)
        sprite.position = CGPoint(x: bounds.midX, y: bounds.midY)
        CATransaction.commit()
    }

    func setActive(_ active: Bool) {
        guard isActive != active else { return }
        isActive = active
        if active {
            showMood(animated: false)
        } else {
            blinkTask?.cancel()
            blinkTask = nil
            sprite.removeAllAnimations()
            setPose(CATransform3DIdentity)
        }
    }

    func setMood(_ mood: BearMoodState, isDark: Bool) {
        if self.isDark != isDark {
            self.isDark = isDark
            floorShadow.opacity = isDark ? 0.30 : 0.07
        }
        guard mood != currentMood else { return }
        currentMood = mood
        if isActive { showMood(animated: true) }
    }

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private func showMood(animated: Bool) {
        blinkTask?.cancel()
        blinkTask = nil
        sprite.removeAnimation(forKey: "blink")
        sprite.removeAnimation(forKey: "mood")
        if animated && !reduceMotion {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.18
            sprite.add(fade, forKey: "mood")
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sprite.contents = BearAssetCache.cgImage(for: currentMood, maxPixelSize: 192)
        CATransaction.commit()

        // The sleeping pose already has closed eyes. Delay GPU work until a
        // blink is actually visible, so a quick menu bar check costs no frames.
        guard currentMood != .chill, !reduceMotion else { return }
        blinkTask = Task { [weak self, mood = currentMood] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .milliseconds(Int.random(in: 4200...6800)),
                                         tolerance: .milliseconds(250))
                } catch { return }
                guard !Task.isCancelled, self?.isActive == true else { return }
                let frames = await KumaBlinkRenderer.shared.frames(for: mood)
                guard !Task.isCancelled, let self, self.isActive, self.currentMood == mood,
                      !self.reduceMotion, frames.count == 4 else { return }
                let blink = CAKeyframeAnimation(keyPath: "contents")
                blink.values = [frames[0], frames[1], frames[2], frames[3], frames[2], frames[1], frames[0]]
                blink.calculationMode = .discrete
                blink.duration = 0.17
                self.sprite.add(blink, forKey: "blink")
            }
        }
    }

    private func setPose(_ transform: CATransform3D) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sprite.transform = transform
        CATransaction.commit()
    }

    func beginDrag() {
        sprite.removeAnimation(forKey: "spring")
    }

    func updateDrag(deltaX: CGFloat, deltaY: CGFloat) {
        guard isActive, !reduceMotion else { return }
        let x = deltaX / (50 + abs(deltaX))
        let y = deltaY / (50 + abs(deltaY))
        var pose = CATransform3DIdentity
        pose.m34 = -1 / 240
        pose = CATransform3DTranslate(pose, x * 8, y * 7, 0)
        pose = CATransform3DRotate(pose, x * 0.42, 0, 1, 0)
        setPose(CATransform3DRotate(pose, -y * 0.35, 1, 0, 0))
    }

    func endDrag() {
        let pose = sprite.transform
        setPose(CATransform3DIdentity)
        springBack(from: pose)
    }

    func triggerPoke() {
        springBack(from: CATransform3DMakeScale(1.06, 0.90, 1))
    }

    private func springBack(from pose: CATransform3D) {
        guard isActive, !reduceMotion else { return }
        let spring = CASpringAnimation(keyPath: "transform")
        spring.fromValue = NSValue(caTransform3D: pose)
        spring.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        spring.stiffness = 220
        spring.damping = 16
        spring.duration = spring.settlingDuration
        sprite.add(spring, forKey: "spring")
    }

    func drawSnapshot(in ctx: CGContext) {
        ctx.setFillColor(NSColor(white: 0, alpha: CGFloat(floorShadow.opacity)).cgColor)
        ctx.fillEllipse(in: shadowRect)
        guard let cg = BearAssetCache.cgImage(for: currentMood, maxPixelSize: 192) else { return }
        ctx.saveGState()
        ctx.translateBy(x: 0, y: bounds.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: bounds.insetBy(dx: 5, dy: 5))
        ctx.restoreGState()
    }
}

/// Bake one strip per awake mood away from the main actor. A missing shader
/// or device simply leaves the original image on screen.
private actor KumaBlinkRenderer {
    static let shared = KumaBlinkRenderer()
    private var cache: [BearMoodState: [CGImage]] = [:]

    func frames(for mood: BearMoodState) -> [CGImage] {
        if let frames = cache[mood] { return frames }
        let frames = Self.bake(mood)
        cache[mood] = frames
        return frames
    }

    static func eyeCalibration(for mood: BearMoodState) -> (SIMD4<Float>, SIMD4<Float>) {
        switch mood {
        case .chill:
            return (SIMD4<Float>(0, 0, 0, 0), SIMD4<Float>(0, 0, 0, 0))
        case .working:
            return (
                SIMD4<Float>(0.421, 0.298, 0.034, 0.034),
                SIMD4<Float>(0.605, 0.297, 0.023, 0.032)
            )
        case .busy:
            return (
                SIMD4<Float>(0.548, 0.312, 0.034, 0.035),
                SIMD4<Float>(0.732, 0.313, 0.022, 0.034)
            )
        case .overheated:
            return (
                SIMD4<Float>(0.444, 0.349, 0.033, 0.022),
                SIMD4<Float>(0.612, 0.347, 0.022, 0.021)
            )
        }
    }

    private static func loadShaderLibrary(device: MTLDevice) throws -> MTLLibrary {
        if let url = Bundle.main.url(forResource: "SpatialKuma", withExtension: "metallib") {
            return try device.makeLibrary(URL: url)
        }
        // Fallback for unbundled `swift run` dev invocations (resolved relative to this source file)
        let devMetalURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // Views/
            .deletingLastPathComponent() // Bio/
            .appendingPathComponent("Shaders/SpatialKuma.metal")
        let src = try String(contentsOf: devMetalURL, encoding: .utf8)
        return try device.makeLibrary(source: src, options: nil)
    }

    static func bake(_ mood: BearMoodState) -> [CGImage] {
        guard let image = BearAssetCache.cgImage(for: mood, maxPixelSize: 192),
              let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue(),
              let library = try? loadShaderLibrary(device: device),
              let kernel = library.makeFunction(name: "bake_kuma_blink"),
              let pipeline = try? device.makeComputePipelineState(function: kernel) else { return [] }

        let w = image.width, h = image.height
        let atlasWidth = 4 * w
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        func bitmap(width: Int) -> CGContext? {
            CGContext(data: nil, width: width, height: h, bitsPerComponent: 8,
                      bytesPerRow: width * 4, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        }
        func texture(width: Int, usage: MTLTextureUsage) -> MTLTexture? {
            let desc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba8Unorm, width: width, height: h, mipmapped: false)
            desc.storageMode = .shared
            desc.usage = usage
            return device.makeTexture(descriptor: desc)
        }
        guard let input = bitmap(width: w), let output = bitmap(width: atlasWidth),
              let source = texture(width: w, usage: .shaderRead),
              let atlas = texture(width: atlasWidth, usage: .shaderWrite),
              let cmd = queue.makeCommandBuffer(),
              let enc = cmd.makeComputeCommandEncoder() else { return [] }

        input.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let pixels = input.data, let result = output.data else { return [] }
        source.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0,
                       withBytes: pixels, bytesPerRow: input.bytesPerRow)
        let (left, right) = eyeCalibration(for: mood)
        let eyes = [left, right]
        enc.setComputePipelineState(pipeline)
        enc.setTexture(source, index: 0)
        enc.setTexture(atlas, index: 1)
        eyes.withUnsafeBytes { buffer in
            enc.setBytes(buffer.baseAddress!, length: buffer.count, index: 0)
        }
        enc.dispatchThreads(MTLSize(width: atlasWidth, height: h, depth: 1),
                            threadsPerThreadgroup: MTLSize(width: 16, height: 8, depth: 1))
        enc.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()
        guard cmd.status == .completed else { return [] }
        atlas.getBytes(result, bytesPerRow: output.bytesPerRow,
                       from: MTLRegionMake2D(0, 0, atlasWidth, h), mipmapLevel: 0)
        guard let sheet = output.makeImage() else { return [] }
        return (0..<4).compactMap { sheet.cropping(to: CGRect(x: $0 * w, y: 0, width: w, height: h)) }
    }
}

extension MetalSpatialKumaView {
    /// Preview the same cached poses used by the live view.
    static func renderOffscreenProofSheet(to url: URL) {
        let size = 192
        let width = 4 * size, height = BearMoodState.allCases.count * size
        guard let ctx = CGContext(data: nil, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.setFillColor(NSColor(white: 0.1, alpha: 1).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        for (row, mood) in BearMoodState.allCases.enumerated() {
            let frames = KumaBlinkRenderer.bake(mood)
            guard frames.count == 4 else { return }
            for (i, frame) in frames.enumerated() {
                ctx.draw(frame, in: CGRect(x: size * i, y: height - size * (row + 1), width: size, height: size))
            }
        }
        guard let image = ctx.makeImage(),
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return }
        do {
            try data.write(to: url)
            print("Saved Metal blink frames: \(url.path)")
        } catch {
            NSLog("Could not save blink frames: \(error)")
        }
    }
}
