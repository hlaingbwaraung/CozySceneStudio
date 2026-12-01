import CoreGraphics
import CoreImage
import CoreText
import Foundation

/// High-precision deterministic frame renderer for CozySceneStudio.
/// Uses pixel-exact A8 alpha masks so window rain NEVER leaks into the room,
/// and supports per-item Color & Text editing for every object in the study room.
public final class SceneRenderer: @unchecked Sendable {
    private let ciContext: CIContext
    private let colorSpace = CGColorSpaceCreateDeviceRGB()
    private let grainTile: CGImage?

    // Pixel-exact DeviceGray masks calibrated to Cozy_Rainy_Night_Study_Room.png
    private let windowGlassMask: CGImage?
    private let itemMasks: [RoomItemKind: CGImage]
    private let cacheLock = NSLock()
    private var decodedMaskCache: [Int: CGImage] = [:]
    private var decodedStickerCache: [Int: CGImage] = [:]

    // Fallback window polygons (used only if a mask resource is unavailable)
    private let leftPaneNorm: [CGPoint] = [
        CGPoint(x: 0.568, y: 0.028),
        CGPoint(x: 0.715, y: 0.002),
        CGPoint(x: 0.715, y: 0.546),
        CGPoint(x: 0.568, y: 0.528)
    ]

    private let rightPaneNorm: [CGPoint] = [
        CGPoint(x: 0.739, y: 0.002),
        CGPoint(x: 0.913, y: 0.002),
        CGPoint(x: 0.931, y: 0.145),
        CGPoint(x: 0.950, y: 0.295),
        CGPoint(x: 0.952, y: 0.340),
        CGPoint(x: 0.941, y: 0.455),
        CGPoint(x: 0.934, y: 0.564),
        CGPoint(x: 0.739, y: 0.550)
    ]

    private let laptopScreenNorm: [CGPoint] = [
        CGPoint(x: 0.708, y: 0.508),
        CGPoint(x: 0.777, y: 0.510),
        CGPoint(x: 0.746, y: 0.668),
        CGPoint(x: 0.687, y: 0.648)
    ]

    private let posterQuadNorm: [CGPoint] = [
        CGPoint(x: 0.179, y: 0.075),
        CGPoint(x: 0.273, y: 0.097),
        CGPoint(x: 0.273, y: 0.340),
        CGPoint(x: 0.179, y: 0.330)
    ]

    private let apartmentWindowsNorm: [CGRect] = [
        CGRect(x: 0.666, y: 0.258, width: 0.021, height: 0.048),
        CGRect(x: 0.799, y: 0.246, width: 0.025, height: 0.058),
        CGRect(x: 0.829, y: 0.264, width: 0.046, height: 0.045),
        CGRect(x: 0.883, y: 0.236, width: 0.024, height: 0.052),
        CGRect(x: 0.829, y: 0.372, width: 0.027, height: 0.038),
        CGRect(x: 0.925, y: 0.312, width: 0.020, height: 0.036),
        CGRect(x: 0.768, y: 0.255, width: 0.020, height: 0.042),
        CGRect(x: 0.800, y: 0.375, width: 0.020, height: 0.038)
    ]

    public init() {
        self.ciContext = CIContext(options: [.cacheIntermediates: false])
        self.grainTile = Self.makeGrainTile(size: 128)
        self.windowGlassMask = CozySceneResources.loadAlphaMask(named: "mask_window_glass")

        var loaded: [RoomItemKind: CGImage] = [:]
        for kind in RoomItemKind.allCases {
            if let mask = CozySceneResources.loadAlphaMask(named: kind.maskFileName) {
                loaded[kind] = mask
            }
        }
        self.itemMasks = loaded
    }

    public func resolveMask(for target: EditableObjectTarget, project: SceneProject) -> CGImage? {
        switch target {
        case .roomItem(let kind):
            if let customData = project.roomObjectCustomMasks[kind.rawValue] {
                return cachedMask(for: customData)
            }
            return itemMasks[kind]
        case .custom(let id):
            guard let layer = project.customObjects.first(where: { $0.id == id }),
                  let data = layer.maskPNGData else { return nil }
            return cachedMask(for: data)
        }
    }

    private func cachedMask(for data: Data) -> CGImage? {
        let key = data.hashValue ^ (data.count &* 31)
        cacheLock.lock()
        if let hit = decodedMaskCache[key] {
            cacheLock.unlock()
            return hit
        }
        cacheLock.unlock()
        guard let decoded = MagicSelectionEngine.decodeMaskImage(from: data) else { return nil }
        cacheLock.lock()
        if decodedMaskCache.count > 48 { decodedMaskCache.removeAll() }
        decodedMaskCache[key] = decoded
        cacheLock.unlock()
        return decoded
    }

    private func cachedSticker(for data: Data) -> CGImage? {
        let key = data.hashValue ^ (data.count &* 17)
        cacheLock.lock()
        if let hit = decodedStickerCache[key] {
            cacheLock.unlock()
            return hit
        }
        cacheLock.unlock()
        guard let decoded = MagicSelectionEngine.decodeStickerImage(from: data) else { return nil }
        cacheLock.lock()
        if decodedStickerCache.count > 32 { decodedStickerCache.removeAll() }
        decodedStickerCache[key] = decoded
        cacheLock.unlock()
        return decoded
    }

    private static func makeGrainTile(size: Int) -> CGImage? {
        var bytes = [UInt8](repeating: 0, count: size * size * 4)
        var state: UInt32 = 0x1234_5678
        for i in stride(from: 0, to: bytes.count, by: 4) {
            state ^= state << 13
            state ^= state >> 17
            state ^= state << 5
            let v = UInt8(state & 0xFF)
            bytes[i] = v
            bytes[i + 1] = v
            bytes[i + 2] = v
            bytes[i + 3] = 255
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(
            width: size,
            height: size,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: size * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }

    private func hash(_ n: Int) -> Double {
        var x = UInt64(bitPattern: Int64(n &* 374_761_393 &+ 668_265_263))
        x = (x ^ (x >> 13)) &* 1_274_126_177
        x = x ^ (x >> 16)
        return Double(x % 100_000) / 100_000.0
    }

    public static func positiveMod(_ value: Double, _ modulus: Double) -> Double {
        guard modulus > 0 else { return 0 }
        let r = value.truncatingRemainder(dividingBy: modulus)
        return r < 0 ? r + modulus : r
    }

    public static func lightningPeriod(project: SceneProject) -> Double {
        max(3.5, 16.0 - project.lightningFrequency * 11.5)
    }

    public static func lightningIntensity(at time: Double, project: SceneProject) -> Double {
        guard project.lightningEnabled, project.lightningFrequency > 0.01, time >= 0 else { return 0 }
        let period = lightningPeriod(project: project)
        let offsetTime = time - 2.2
        guard offsetTime >= 0 else { return 0 }
        let phase = positiveMod(offsetTime, period)
        if phase < 0.09 {
            return sin((phase / 0.09) * .pi) * 0.95
        } else if phase > 0.14 && phase < 0.30 {
            return sin(((phase - 0.14) / 0.16) * .pi) * 0.65
        }
        return 0
    }

    public static func thunderEnvelope(at time: Double, project: SceneProject) -> Double {
        guard project.lightningEnabled, project.lightningFrequency > 0.01, time >= 0 else { return 0 }
        let period = lightningPeriod(project: project)
        let offsetTime = time - 2.38
        guard offsetTime >= 0 else { return 0 }
        let phase = positiveMod(offsetTime, period)
        if phase < 0.12 {
            return phase / 0.12
        } else if phase < 2.35 {
            let decay = exp(-(phase - 0.12) * 1.45)
            let rumble = 0.78 + 0.22 * sin(phase * 14.0)
            return max(0, min(1.0, decay * rumble))
        }
        return 0
    }

    public static func cameraParameters(
        project: SceneProject,
        time: Double
    ) -> (scale: Double, panNormX: Double, panNormY: Double) {
        let clampedTime = max(0, time)
        let u = project.duration > 0 ? positiveMod(clampedTime, project.duration) / project.duration : 0
        let camEnv = project.trackEnvelope("camera", normalizedTime: u)
        guard project.cameraEnabled && camEnv > 0.001 else {
            return (1.0, 0.0, 0.0)
        }
        let loopAngle = u * .pi * 2.0
        let zoomWave = project.loopSeamless ? (0.5 - 0.5 * cos(loopAngle)) : (sin(clampedTime * 0.35) * 0.5 + 0.5)
        let scale = 1.0 + project.cameraZoomAmount * zoomWave * camEnv
        let panX = sin(loopAngle) * project.cameraPanX * camEnv
        let panY = cos(loopAngle * 0.5) * project.cameraPanY * camEnv
        return (scale, panX, panY)
    }

    public static func cameraTransformedNormalizedPoint(
        _ norm: CGPoint,
        project: SceneProject,
        time: Double
    ) -> CGPoint {
        let cam = cameraParameters(project: project, time: time)
        let x = 0.5 + cam.panNormX + (norm.x - 0.5) * cam.scale
        let y = 0.5 + cam.panNormY + (norm.y - 0.5) * cam.scale
        return CGPoint(x: x, y: y)
    }

    /// Clips a top-left-flipped CGContext using an upright A8 alpha mask so row 0 of the mask
    /// always maps cleanly to the TOP of the scene (never inverted!).
    private func clipWithTopDownMask(_ mask: CGImage, in ctx: CGContext, size: CGSize) {
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.clip(to: CGRect(origin: .zero, size: size), mask: mask)
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
    }

    /// Renders a single CGImage frame at `time` (seconds) at target `size`.
    public func renderFrame(
        baseImage: CGImage,
        project: SceneProject,
        time: Double,
        size: CGSize,
        voiceLevel: Float = 0.0,
        highlightedObjectMask: CGImage? = nil
    ) -> CGImage? {
        let width = Int(size.width.rounded())
        let height = Int(size.height.rounded())
        guard width > 0, height > 0 else { return nil }

        let renderSize = CGSize(width: width, height: height)
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        ctx.interpolationQuality = .high

        // Flip to top-left origin so all normalized coordinates match image/UI coordinates
        ctx.translateBy(x: 0, y: renderSize.height)
        ctx.scaleBy(x: 1, y: -1)

        let clampedTime = max(0, time)
        let u = project.duration > 0 ? Self.positiveMod(clampedTime, project.duration) / project.duration : 0

        // 1. Camera Motion Transform
        ctx.saveGState()
        let cam = Self.cameraParameters(project: project, time: clampedTime)
        if abs(cam.scale - 1.0) > 0.0001 || abs(cam.panNormX) > 0.0001 || abs(cam.panNormY) > 0.0001 {
            ctx.translateBy(
                x: renderSize.width * (0.5 + cam.panNormX),
                y: renderSize.height * (0.5 + cam.panNormY)
            )
            ctx.scaleBy(x: cam.scale, y: cam.scale)
            ctx.translateBy(x: -renderSize.width * 0.5, y: -renderSize.height * 0.5)
        }

        // Draw base artwork upright
        ctx.saveGState()
        ctx.translateBy(x: 0, y: renderSize.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(baseImage, in: CGRect(origin: .zero, size: renderSize))
        ctx.restoreGState()

        // 2. Universal "Edit Everything on Any Object" Pipeline (All 14 Room Objects + Custom Magic/Brushed Objects)
        drawAllEditableObjects(
            in: ctx,
            baseImage: baseImage,
            size: renderSize,
            project: project,
            time: clampedTime
        )

        // 3. Wall Poster Custom Text & Colors
        if project.customPosterEnabled {
            drawCustomPoster(in: ctx, size: renderSize, project: project)
        }

        // 4. Custom Text Printed on Pink Mug
        if project.mugCustomTextEnabled {
            drawCustomMugText(in: ctx, size: renderSize, project: project)
        }

        // 5. Distant Apartment Building Twinkling Lights (strictly masked inside window glass!)
        let lightEnv = project.trackEnvelope("lighting", normalizedTime: u)
        if project.apartmentLightsEnabled && lightEnv > 0.001 {
            drawApartmentLights(in: ctx, size: renderSize, project: project, time: clampedTime, envelope: lightEnv)
        }

        // 6. Pixel-Exact Masked Window Rain, Glass Droplets, Mist & Lightning (ZERO RAIN IN ROOM!)
        let rainEnv = project.trackEnvelope("rain", normalizedTime: u)
        let lightning = (project.rainEnabled && rainEnv > 0.001) ? Self.lightningIntensity(at: clampedTime, project: project) * rainEnv : 0
        if project.rainEnabled && rainEnv > 0.001 {
            drawWindowRainAndStorm(
                in: ctx,
                size: renderSize,
                project: project,
                time: clampedTime,
                lightning: lightning,
                envelope: rainEnv
            )
        }

        // 7. Laptop Animated Code / Custom Text & Screen Glow
        let laptopEnv = project.trackEnvelope("laptop", normalizedTime: u)
        if (project.laptopAnimEnabled || project.laptopCustomTextEnabled) && laptopEnv > 0.001 {
            drawLaptopAnimation(in: ctx, size: renderSize, project: project, time: clampedTime, envelope: laptopEnv)
        }

        // 8. Desk Lamp & Bunny Nightlight Glows + Subtle Lightning Spill
        if lightEnv > 0.001 || lightning > 0.01 {
            drawRoomLighting(
                in: ctx,
                size: renderSize,
                project: project,
                time: clampedTime,
                lightning: lightning,
                envelope: lightEnv,
                voiceLevel: voiceLevel
            )
        }

        // 9. Rising Hot Steam from Mug
        let steamEnv = project.trackEnvelope("steam", normalizedTime: u)
        if project.mugSteamEnabled && steamEnv > 0.001 {
            drawMugSteam(in: ctx, size: renderSize, project: project, time: clampedTime, envelope: steamEnv)
        }

        // 10. Floating Warm Dust Motes & Bokeh
        let dustEnv = project.trackEnvelope("particles", normalizedTime: u)
        if project.dustMotesEnabled && dustEnv > 0.001 {
            drawDustMotes(in: ctx, size: renderSize, project: project, time: clampedTime, envelope: dustEnv)
        }

        // Optional live selection highlight overlay (ONLY used in editor preview when Magic Pick / Brush / Show Mask is active)
        if let hiMask = highlightedObjectMask {
            ctx.saveGState()
            clipWithTopDownMask(hiMask, in: ctx, size: renderSize)
            ctx.setFillColor(CGColor(red: 0.22, green: 0.78, blue: 1.0, alpha: 0.30))
            ctx.fill(CGRect(origin: .zero, size: renderSize))
            ctx.restoreGState()
        }

        ctx.restoreGState() // End camera transform

        // 11. Post-Processing: Vignette, Scanlines & Film Grain
        drawVignetteAndFilmLook(in: ctx, size: renderSize, project: project, time: clampedTime)

        // 12. Study Video Overlay
        let overlayEnv = project.trackEnvelope("overlay", normalizedTime: u)
        if project.overlayEnabled && overlayEnv > 0.001 {
            drawStudyOverlay(
                in: ctx,
                size: renderSize,
                project: project,
                time: clampedTime,
                envelope: overlayEnv,
                voiceLevel: voiceLevel
            )
        }

        // 13. Timed Cinema Subtitles
        let subEnv = project.trackEnvelope("subtitles", normalizedTime: u)
        if project.subtitlesEnabled && subEnv > 0.001 {
            drawSubtitles(in: ctx, size: renderSize, project: project, time: clampedTime, envelope: subEnv)
        }

        guard let rawImage = ctx.makeImage() else { return nil }
        return applyColorGrading(to: rawImage, project: project) ?? rawImage
    }

    // MARK: - Universal "Edit Everything on Any Object" Pipeline

    private func drawAllEditableObjects(
        in ctx: CGContext,
        baseImage: CGImage,
        size: CGSize,
        project: SceneProject,
        time: Double
    ) {
        // 1. All 14 built-in pixel-exact room objects in natural back-to-front depth order
        for kind in RoomItemKind.renderOrder {
            let edit = project.objectEdit(for: kind)
            guard edit.hasVisualChanges else { continue }
            let mask: CGImage?
            if let customMaskData = project.roomObjectCustomMasks[kind.rawValue] {
                mask = cachedMask(for: customMaskData)
            } else {
                mask = itemMasks[kind]
            }
            applyObjectEdit(
                edit,
                mask: mask,
                anchorNorm: kind.hotspot,
                isSaturated: kind.isSaturated,
                in: ctx,
                baseImage: baseImage,
                size: size,
                time: time
            )
        }

        // 2. All user-created custom objects (Magic Pick, Brushed, Shape, or Free Text/Sticker on ANY image!)
        for layer in project.customObjects {
            guard layer.edit.hasVisualChanges else { continue }
            let mask = layer.maskPNGData.flatMap { cachedMask(for: $0) }
            applyObjectEdit(
                layer.edit,
                mask: mask,
                anchorNorm: layer.hotspot,
                isSaturated: layer.isSaturated,
                in: ctx,
                baseImage: baseImage,
                size: size,
                time: time
            )
        }
    }

    private func applyObjectEdit(
        _ edit: ObjectEditSettings,
        mask: CGImage?,
        anchorNorm: CGPoint,
        isSaturated: Bool,
        in ctx: CGContext,
        baseImage: CGImage,
        size: CGSize,
        time: Double
    ) {
        let fullRect = CGRect(origin: .zero, size: size)
        let scaleFactor = size.width / 1024.0

        // Compute live animation offsets & pulses
        let phase = time * edit.animationSpeed * 2.0 * .pi * 0.45
        var animDX = 0.0
        var animDY = 0.0
        var animScale = 1.0
        var animRotDeg = 0.0
        var animHueDeg = 0.0
        var glowPulseMul = 1.0

        switch edit.animationStyle {
        case .none:
            break
        case .float:
            animDY = sin(phase) * 0.022 * edit.animationAmount
            animDX = cos(phase * 0.5) * 0.006 * edit.animationAmount
        case .sway:
            animRotDeg = sin(phase) * 7.5 * edit.animationAmount
        case .bounce:
            let b = abs(sin(phase * 1.35))
            animScale = 1.0 + b * 0.085 * edit.animationAmount
            animDY = -b * 0.012 * edit.animationAmount
        case .pulseGlow:
            glowPulseMul = 0.55 + 0.75 * (0.5 + 0.5 * sin(phase * 1.25))
        case .rainbow:
            animHueDeg = Self.positiveMod(time * 55.0 * edit.animationSpeed, 360.0) - 180.0
        }

        let totalDX = (edit.offsetX + animDX) * size.width
        let totalDY = (edit.offsetY + animDY) * size.height
        let totalScale = max(0.2, edit.scale * animScale)
        let totalRotRad = (edit.rotationDegrees + animRotDeg) * .pi / 180.0
        let anchorPt = CGPoint(x: anchorNorm.x * size.width, y: anchorNorm.y * size.height)

        let needsCutoutTransform = abs(totalDX) > 0.25
            || abs(totalDY) > 0.25
            || abs(totalScale - 1.0) > 0.002
            || abs(totalRotRad) > 0.002

        // 1. Optional Object Silhouette Glow / Aura (rendered behind the object in .screen blend)
        if let mask = mask, (edit.glowEnabled || edit.animationStyle == .pulseGlow) {
            let glowStrength = (edit.glowEnabled ? edit.glowIntensity : 0.65) * glowPulseMul
            if glowStrength > 0.02 {
                drawObjectSilhouetteGlow(
                    mask: mask,
                    color: edit.glowColor,
                    intensity: glowStrength,
                    anchorPt: anchorPt,
                    dx: totalDX,
                    dy: totalDY,
                    scale: totalScale,
                    rotRad: totalRotRad,
                    in: ctx,
                    size: size
                )
            }
        }

        // 2. Masked Object Pixel Edits (In-Place OR Transformed Cutout)
        if let mask = mask {
            let effectiveHue = edit.hueShift + animHueDeg
            let filteredSource: CGImage?
            if edit.hasPixelToneChanges {
                filteredSource = applyPerObjectCIFilters(
                    to: baseImage,
                    hueDegrees: effectiveHue,
                    saturation: edit.saturation,
                    brightness: edit.brightness,
                    contrast: edit.contrast,
                    blurRadius: edit.blurRadius * scaleFactor
                )
            } else {
                filteredSource = nil
            }

            if !needsCutoutTransform {
                // Fast pixel-exact in-place edit (zero edge artifacts!)
                ctx.saveGState()
                clipWithTopDownMask(mask, in: ctx, size: size)

                if let filtered = filteredSource {
                    ctx.saveGState()
                    ctx.translateBy(x: 0, y: size.height)
                    ctx.scaleBy(x: 1, y: -1)
                    ctx.draw(filtered, in: fullRect)
                    ctx.restoreGState()
                }

                if edit.colorEnabled && edit.colorStrength > 0.01 {
                    applyColorTintFill(edit.color, strength: edit.colorStrength, isSaturated: isSaturated, in: ctx, rect: fullRect)
                }

                // Dim / fade / hide object cleanly if opacity < 1.0
                if edit.opacity < 0.99 {
                    let dimAlpha = max(0, min(1, 1.0 - edit.opacity))
                    if let blurredBG = applyPerObjectCIFilters(
                        to: baseImage,
                        hueDegrees: 0,
                        saturation: 0.75,
                        brightness: -0.18,
                        contrast: 0.92,
                        blurRadius: 18.0 * scaleFactor
                    ) {
                        ctx.saveGState()
                        ctx.setAlpha(CGFloat(dimAlpha))
                        ctx.translateBy(x: 0, y: size.height)
                        ctx.scaleBy(x: 1, y: -1)
                        ctx.draw(blurredBG, in: fullRect)
                        ctx.restoreGState()
                    } else {
                        ctx.setFillColor(CGColor(red: 0.05, green: 0.06, blue: 0.10, alpha: dimAlpha * 0.85))
                        ctx.fill(fullRect)
                    }
                }
                ctx.restoreGState()
            } else {
                // Cutout & Transform path: move, scale, rotate, float, sway, or bounce ANY object!
                let width = Int(size.width)
                let height = Int(size.height)
                if width > 0, height > 0, let cutCtx = CGContext(
                    data: nil,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width * 4,
                    space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ) {
                    cutCtx.interpolationQuality = .high
                    cutCtx.translateBy(x: 0, y: size.height)
                    cutCtx.scaleBy(x: 1, y: -1)
                    clipWithTopDownMask(mask, in: cutCtx, size: size)

                    // Draw source (or filtered source) upright into cutout buffer
                    cutCtx.saveGState()
                    cutCtx.translateBy(x: 0, y: size.height)
                    cutCtx.scaleBy(x: 1, y: -1)
                    cutCtx.draw(filteredSource ?? baseImage, in: fullRect)
                    cutCtx.restoreGState()

                    if edit.colorEnabled && edit.colorStrength > 0.01 {
                        applyColorTintFill(edit.color, strength: edit.colorStrength, isSaturated: isSaturated, in: cutCtx, rect: fullRect)
                    }

                    if let cutoutImg = cutCtx.makeImage() {
                        // Softly blend source silhouette area so moving object doesn't leave a sharp ghost behind
                        if let softFill = applyPerObjectCIFilters(
                            to: baseImage,
                            hueDegrees: 0,
                            saturation: 0.85,
                            brightness: -0.05,
                            contrast: 0.95,
                            blurRadius: 14.0 * scaleFactor
                        ) {
                            ctx.saveGState()
                            clipWithTopDownMask(mask, in: ctx, size: size)
                            ctx.setAlpha(0.75)
                            ctx.translateBy(x: 0, y: size.height)
                            ctx.scaleBy(x: 1, y: -1)
                            ctx.draw(softFill, in: fullRect)
                            ctx.restoreGState()
                        }

                        // Draw transformed object cutout cleanly around its centroid
                        ctx.saveGState()
                        ctx.setAlpha(CGFloat(max(0, min(1, edit.opacity))))
                        ctx.translateBy(x: anchorPt.x + totalDX, y: anchorPt.y + totalDY)
                        ctx.rotate(by: CGFloat(totalRotRad))
                        ctx.scaleBy(x: CGFloat(totalScale), y: CGFloat(totalScale))
                        ctx.translateBy(x: -anchorPt.x, y: -anchorPt.y)

                        ctx.translateBy(x: 0, y: size.height)
                        ctx.scaleBy(x: 1, y: -1)
                        ctx.draw(cutoutImg, in: fullRect)
                        ctx.restoreGState()
                    }
                }
            }
        }

        // 3. Optional Custom Sticker / Photo / Logo Overlay on ANY Object
        if let stickerData = edit.stickerPNGData, let stickerImg = cachedSticker(for: stickerData) {
            let imgW = max(1.0, Double(stickerImg.width))
            let imgH = max(1.0, Double(stickerImg.height))
            let drawW = max(16.0, edit.stickerScale * size.width)
            let drawH = drawW * (imgH / imgW)
            let cx = anchorPt.x + totalDX + edit.stickerOffsetX * size.width
            let cy = anchorPt.y + totalDY + edit.stickerOffsetY * size.height
            let rot = totalRotRad + edit.stickerRotation * .pi / 180.0

            ctx.saveGState()
            ctx.setAlpha(CGFloat(max(0, min(1, edit.stickerOpacity * edit.opacity))))
            ctx.translateBy(x: cx, y: cy)
            ctx.rotate(by: CGFloat(rot))
            // Locally un-flip so sticker image draws right-side up
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(stickerImg, in: CGRect(x: -drawW * 0.5, y: -drawH * 0.5, width: drawW, height: drawH))
            ctx.restoreGState()
        }

        // 4. Optional Custom Text Label on ANY Object
        let trimmedText = edit.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if edit.textEnabled && !trimmedText.isEmpty {
            let cx = anchorPt.x + totalDX + edit.textOffsetX * size.width
            let cy = anchorPt.y + totalDY + edit.textOffsetY * size.height
            let rot = totalRotRad + edit.textRotation * .pi / 180.0
            let fontSize = max(9.0, edit.textSize * scaleFactor)

            let approxW = max(46.0 * scaleFactor, Double(trimmedText.count) * fontSize * 0.60 + 22.0 * scaleFactor)
            let boxW = min(size.width * 0.65, approxW)
            let boxH = fontSize * 1.55 + 6.0 * scaleFactor

            ctx.saveGState()
            ctx.setAlpha(CGFloat(max(0.05, min(1.0, edit.opacity))))
            ctx.translateBy(x: cx, y: cy)
            ctx.rotate(by: CGFloat(rot))

            if edit.textBgOpacity > 0.02 {
                let pillRect = CGRect(x: -boxW * 0.5, y: -boxH * 0.5, width: boxW, height: boxH)
                let pillPath = CGPath(
                    roundedRect: pillRect,
                    cornerWidth: 8.0 * scaleFactor,
                    cornerHeight: 8.0 * scaleFactor,
                    transform: nil
                )
                ctx.addPath(pillPath)
                ctx.setFillColor(edit.textBgColor.cgColor(alpha: edit.textBgOpacity))
                ctx.fillPath()
                ctx.addPath(pillPath)
                ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.18 * edit.textBgOpacity))
                ctx.setLineWidth(1.0 * scaleFactor)
                ctx.strokePath()
            }

            let baselineY = fontSize * 0.34
            drawTextLine(
                trimmedText,
                in: ctx,
                at: CGPoint(x: 1.0 * scaleFactor, y: baselineY + 1.1 * scaleFactor),
                fontName: "HelveticaNeue-Bold",
                fontSize: fontSize,
                color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.45),
                alignment: .center,
                maxWidth: boxW - 10.0 * scaleFactor
            )
            drawTextLine(
                trimmedText,
                in: ctx,
                at: CGPoint(x: 0, y: baselineY),
                fontName: "HelveticaNeue-Bold",
                fontSize: fontSize,
                color: edit.textColor.cgColor(alpha: 0.98),
                alignment: .center,
                maxWidth: boxW - 10.0 * scaleFactor
            )
            ctx.restoreGState()
        }
    }

    private func applyColorTintFill(
        _ color: SceneColor,
        strength: Double,
        isSaturated: Bool,
        in ctx: CGContext,
        rect: CGRect
    ) {
        if isSaturated {
            ctx.setBlendMode(.color)
            ctx.setFillColor(color.cgColor(alpha: strength))
            ctx.fill(rect)
            ctx.setBlendMode(.multiply)
            ctx.setFillColor(color.cgColor(alpha: strength * 0.24))
            ctx.fill(rect)
        } else {
            ctx.setBlendMode(.multiply)
            ctx.setFillColor(color.cgColor(alpha: strength * 0.72))
            ctx.fill(rect)
            ctx.setBlendMode(.color)
            ctx.setFillColor(color.cgColor(alpha: strength * 0.34))
            ctx.fill(rect)
        }
    }

    private func applyPerObjectCIFilters(
        to image: CGImage,
        hueDegrees: Double,
        saturation: Double,
        brightness: Double,
        contrast: Double,
        blurRadius: Double
    ) -> CGImage? {
        var ci = CIImage(cgImage: image)
        let extent = ci.extent

        if abs(hueDegrees) > 0.5, let hueFilter = CIFilter(name: "CIHueAdjust") {
            hueFilter.setValue(ci, forKey: kCIInputImageKey)
            hueFilter.setValue(hueDegrees * .pi / 180.0, forKey: kCIInputAngleKey)
            if let out = hueFilter.outputImage { ci = out }
        }

        if abs(saturation - 1.0) > 0.01 || abs(brightness) > 0.01 || abs(contrast - 1.0) > 0.01,
           let controls = CIFilter(name: "CIColorControls") {
            controls.setValue(ci, forKey: kCIInputImageKey)
            controls.setValue(saturation, forKey: kCIInputSaturationKey)
            controls.setValue(brightness, forKey: kCIInputBrightnessKey)
            controls.setValue(contrast, forKey: kCIInputContrastKey)
            if let out = controls.outputImage { ci = out }
        }

        if blurRadius > 0.1, let blur = CIFilter(name: "CIGaussianBlur") {
            let clamped = ci.clampedToExtent()
            blur.setValue(clamped, forKey: kCIInputImageKey)
            blur.setValue(blurRadius, forKey: kCIInputRadiusKey)
            if let out = blur.outputImage {
                ci = out.cropped(to: extent)
            }
        }

        return ciContext.createCGImage(ci, from: extent)
    }

    private func drawObjectSilhouetteGlow(
        mask: CGImage,
        color: SceneColor,
        intensity: Double,
        anchorPt: CGPoint,
        dx: Double,
        dy: Double,
        scale: Double,
        rotRad: Double,
        in ctx: CGContext,
        size: CGSize
    ) {
        let blurRadius = max(6.0, 18.0 * (size.width / 1024.0))
        let maskCI = CIImage(cgImage: mask)
        let extent = maskCI.extent
        guard let blur = CIFilter(name: "CIGaussianBlur") else { return }
        blur.setValue(maskCI.clampedToExtent(), forKey: kCIInputImageKey)
        blur.setValue(blurRadius, forKey: kCIInputRadiusKey)
        guard let blurredOut = blur.outputImage?.cropped(to: extent),
              let blurredMask = ciContext.createCGImage(blurredOut, from: extent) else { return }

        // Ensure DeviceGray no-alpha mask for clipping the glow aura
        let gw = blurredMask.width
        let gh = blurredMask.height
        guard let grayCtx = CGContext(
            data: nil,
            width: gw,
            height: gh,
            bitsPerComponent: 8,
            bytesPerRow: gw,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return }
        grayCtx.draw(blurredMask, in: CGRect(x: 0, y: 0, width: gw, height: gh))
        guard let glowClipMask = grayCtx.makeImage() else { return }

        ctx.saveGState()
        ctx.translateBy(x: anchorPt.x + dx, y: anchorPt.y + dy)
        ctx.rotate(by: CGFloat(rotRad))
        ctx.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        ctx.translateBy(x: -anchorPt.x, y: -anchorPt.y)

        clipWithTopDownMask(glowClipMask, in: ctx, size: size)
        ctx.setBlendMode(.screen)
        ctx.setFillColor(color.cgColor(alpha: min(0.88, intensity * 0.55)))
        ctx.fill(CGRect(origin: .zero, size: size))
        ctx.restoreGState()
    }

    // MARK: - Custom Text on Pink Mug

    private func drawCustomMugText(
        in ctx: CGContext,
        size: CGSize,
        project: SceneProject
    ) {
        let text = project.mugText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        let scale = size.width / 1024.0
        let baseCol = project.mugEdit.enabled ? project.mugEdit.color : SceneColor(hex: 0xF19CB3)

        ctx.saveGState()
        // Smoothly cover only the bunny decal on the mug front with a cylindrically shaded gradient
        // matching the mug's warm left-side desk-lamp light and deeper right-side shadow.
        let patchRect = CGRect(
            x: 0.758 * size.width,
            y: 0.668 * size.height,
            width: 0.038 * size.width,
            height: 0.062 * size.height
        )
        let patchPath = CGPath(
            roundedRect: patchRect,
            cornerWidth: 11 * scale,
            cornerHeight: 11 * scale,
            transform: nil
        )
        ctx.saveGState()
        ctx.addPath(patchPath)
        ctx.clip()

        let leftShade = SceneColor(
            r: min(1, baseCol.r * 0.94 + 0.05),
            g: min(1, baseCol.g * 0.92 + 0.03),
            b: min(1, baseCol.b * 0.90 + 0.02)
        )
        let midShade = SceneColor(
            r: baseCol.r * 0.85,
            g: baseCol.g * 0.83,
            b: baseCol.b * 0.85
        )
        let rightShade = SceneColor(
            r: baseCol.r * 0.71,
            g: baseCol.g * 0.69,
            b: baseCol.b * 0.74
        )
        let gradColors = [
            leftShade.cgColor(alpha: 0.96),
            midShade.cgColor(alpha: 0.98),
            rightShade.cgColor(alpha: 0.96)
        ] as CFArray
        if let grad = CGGradient(colorsSpace: colorSpace, colors: gradColors, locations: [0.0, 0.52, 1.0]) {
            ctx.drawLinearGradient(
                grad,
                start: CGPoint(x: patchRect.minX, y: patchRect.midY),
                end: CGPoint(x: patchRect.maxX, y: patchRect.midY),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }
        ctx.restoreGState()

        let centerX = patchRect.midX
        let baselineY = patchRect.midY + 4.5 * scale
        let fontSize = max(9, 12.5 * scale)

        // Subtle shadow + crisp custom label text
        drawTextLine(
            text,
            in: ctx,
            at: CGPoint(x: centerX + 0.8 * scale, y: baselineY + 0.9 * scale),
            fontName: "HelveticaNeue-Bold",
            fontSize: fontSize,
            color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.35),
            alignment: .center,
            maxWidth: patchRect.width * 0.94
        )
        drawTextLine(
            text,
            in: ctx,
            at: CGPoint(x: centerX, y: baselineY),
            fontName: "HelveticaNeue-Bold",
            fontSize: fontSize,
            color: project.mugTextColor.cgColor(alpha: 0.96),
            alignment: .center,
            maxWidth: patchRect.width * 0.94
        )
        ctx.restoreGState()
    }

    // MARK: - Path Helpers

    private func addPolygon(_ pts: [CGPoint], to path: CGMutablePath, size: CGSize) {
        guard let first = pts.first else { return }
        path.move(to: CGPoint(x: first.x * size.width, y: first.y * size.height))
        for p in pts.dropFirst() {
            path.addLine(to: CGPoint(x: p.x * size.width, y: p.y * size.height))
        }
        path.closeSubpath()
    }

    // MARK: - Window Rain & Lightning (Offscreen Context + Pixel-Exact Window Glass Mask)

    private func drawWindowRainAndStorm(
        in ctx: CGContext,
        size: CGSize,
        project: SceneProject,
        time: Double,
        lightning: Double,
        envelope: Double
    ) {
        let width = Int(size.width)
        let height = Int(size.height)
        guard width > 0, height > 0 else { return }

        // Pass 1: Cool night sky tint strictly clipped to the pixel-exact window glass mask
        if project.nightBlueBoost > 0.01 {
            ctx.saveGState()
            if let mask = windowGlassMask {
                clipWithTopDownMask(mask, in: ctx, size: size)
            } else {
                let fallback = CGMutablePath()
                addPolygon(leftPaneNorm, to: fallback, size: size)
                addPolygon(rightPaneNorm, to: fallback, size: size)
                ctx.addPath(fallback)
                ctx.clip()
            }
            ctx.setFillColor(project.skyTintColor.cgColor(alpha: project.nightBlueBoost * 0.42 * envelope))
            ctx.fill(CGRect(x: 0.55 * size.width, y: 0, width: 0.45 * size.width, height: 0.60 * size.height))
            ctx.restoreGState()
        }

        // Pass 2: Render rain streaks, glass droplets, mist & lightning into a dedicated clean offscreen CGContext
        // clipped strictly to `windowGlassMask` — mathematically guaranteeing ZERO rain pixels inside the room!
        guard let rainCtx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return }

        rainCtx.translateBy(x: 0, y: size.height)
        rainCtx.scaleBy(x: 1, y: -1)

        if let mask = windowGlassMask {
            clipWithTopDownMask(mask, in: rainCtx, size: size)
        } else {
            let fallback = CGMutablePath()
            addPolygon(leftPaneNorm, to: fallback, size: size)
            addPolygon(rightPaneNorm, to: fallback, size: size)
            rainCtx.addPath(fallback)
            rainCtx.clip()
        }

        let rc = project.rainColor
        let scaleFactor = size.width / 1024.0

        // Condensation mist near bottom glass sill
        if project.glassMist > 0.01 {
            let colors = [
                rc.cgColor(alpha: project.glassMist * 0.30 * envelope),
                rc.cgColor(alpha: 0.0)
            ] as CFArray
            if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 1]) {
                rainCtx.drawLinearGradient(
                    grad,
                    start: CGPoint(x: 0.75 * size.width, y: 0.56 * size.height),
                    end: CGPoint(x: 0.75 * size.width, y: 0.20 * size.height),
                    options: []
                )
            }
        }

        // Sheet lightning flash outside the window
        if lightning > 0.01 {
            rainCtx.setFillColor(CGColor(red: 0.80, green: 0.90, blue: 1.0, alpha: lightning * 0.62 * envelope))
            rainCtx.fill(CGRect(x: 0.55 * size.width, y: 0, width: 0.45 * size.width, height: 0.60 * size.height))
        }

        // Animated falling rain streaks strictly inside window glass
        rainCtx.setLineCap(.round)
        let rainCount = Int(65 + project.rainIntensity * 230)
        let windDX = tan(project.rainWindAngle)

        for i in 0..<rainCount {
            let depth = 0.35 + hash(i * 11 + 3) * 0.95
            let baseX = 0.56 + hash(i * 17 + 7) * 0.40
            let speed = (0.55 + depth * 0.85) * project.rainSpeed
            let phase = Self.positiveMod(hash(i * 23 + 13) + time * speed, 1.0)
            let y = phase * 0.60 - 0.04
            let x = baseX + y * windDX * 0.62

            let len = (0.018 + depth * 0.032) * size.height
            let p0 = CGPoint(x: x * size.width, y: y * size.height)
            let p1 = CGPoint(x: p0.x + windDX * len, y: p0.y + len)

            let alpha = min(0.85, (0.14 + depth * 0.28) * project.rainIntensity * (1.0 + lightning * 0.68) * envelope)
            rainCtx.setStrokeColor(rc.cgColor(alpha: alpha))
            rainCtx.setLineWidth(CGFloat(0.65 + depth * 1.05) * scaleFactor)
            rainCtx.beginPath()
            rainCtx.move(to: p0)
            rainCtx.addLine(to: p1)
            rainCtx.strokePath()
        }

        // Sliding glass raindrop beads & trails
        if project.glassDropsEnabled && project.glassDropsDensity > 0.02 {
            let dropCount = Int(24 + project.glassDropsDensity * 96)
            for i in 0..<dropCount {
                let startX = 0.570 + hash(i * 31 + 19) * 0.378
                let slideSpeed = (0.035 + hash(i * 37 + 29) * 0.095) * project.rainSpeed
                let rawT = Self.positiveMod(hash(i * 41 + 5) + time * slideSpeed, 1.0)
                let wobble = sin(rawT * 24.0 + Double(i)) * 0.0020
                let x = (startX + wobble) * size.width
                let y = rawT * 0.55 * size.height
                let r = CGFloat(1.10 + hash(i * 43 + 11) * 2.0) * scaleFactor

                rainCtx.setStrokeColor(rc.cgColor(alpha: 0.16 * envelope))
                rainCtx.setLineWidth(r * 0.65)
                rainCtx.beginPath()
                rainCtx.move(to: CGPoint(x: x, y: max(0, y - r * 14)))
                rainCtx.addLine(to: CGPoint(x: x, y: y))
                rainCtx.strokePath()

                rainCtx.setFillColor(rc.cgColor(alpha: 0.60 * envelope))
                rainCtx.fillEllipse(in: CGRect(x: x - r, y: y - r * 1.3, width: r * 2, height: r * 2.6))
            }
        }

        // Composite masked rain image onto main scene with authentic .screen blend (locally un-flipped upright!)
        if let rainImg = rainCtx.makeImage() {
            ctx.saveGState()
            ctx.setBlendMode(.screen)
            ctx.translateBy(x: 0, y: size.height)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(rainImg, in: CGRect(origin: .zero, size: size))
            ctx.restoreGState()
        }
    }

    // MARK: - Room Lighting & Glows

    private func drawRoomLighting(
        in ctx: CGContext,
        size: CGSize,
        project: SceneProject,
        time: Double,
        lightning: Double,
        envelope: Double,
        voiceLevel: Float
    ) {
        // Desk Lamp Glow (supports full custom color picker OR warmth slider!)
        if project.deskLampEnabled && project.deskLampIntensity > 0.01 && envelope > 0.001 {
            let flicker = 1.0 - project.deskLampFlicker * 0.14 * (0.5 + 0.5 * sin(time * 7.3) * cos(time * 3.1))
            let voiceLift = 1.0 + Double(voiceLevel) * 0.08
            let strength = project.deskLampIntensity * flicker * envelope * voiceLift

            let lampCol: SceneColor
            if project.deskLampCustomColorEnabled {
                lampCol = project.deskLampColor
            } else {
                lampCol = SceneColor(
                    r: 1.0,
                    g: 0.90 - project.deskLampWarmth * 0.18,
                    b: 0.70 - project.deskLampWarmth * 0.43
                )
            }

            ctx.saveGState()
            ctx.setBlendMode(.screen)
            let barCenter = CGPoint(x: 0.589 * size.width, y: 0.324 * size.height)
            let colors = [
                lampCol.cgColor(alpha: min(0.68, 0.46 * strength)),
                lampCol.cgColor(alpha: min(0.30, 0.16 * strength)),
                lampCol.cgColor(alpha: 0.0)
            ] as CFArray
            if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 0.45, 1.0]) {
                ctx.drawRadialGradient(
                    grad,
                    startCenter: barCenter, startRadius: 4,
                    endCenter: CGPoint(x: 0.595 * size.width, y: 0.56 * size.height),
                    endRadius: size.width * 0.30,
                    options: []
                )
            }
            ctx.restoreGState()
        }

        // Bunny Nightlight Breathing Pulse (supports custom color picker!)
        if project.bunnyLampEnabled && project.bunnyLampPulse > 0.01 && envelope > 0.001 {
            let pulse = 0.55 + 0.45 * sin(time * 2.1 * project.bunnyLampSpeed)
            let alpha = min(0.62, (0.14 + 0.25 * pulse + Double(voiceLevel) * 0.08) * project.bunnyLampPulse * envelope)
            let center = CGPoint(x: 0.564 * size.width, y: 0.538 * size.height)
            let bc = project.bunnyLampColor
            let colors = [
                bc.cgColor(alpha: alpha),
                bc.cgColor(alpha: alpha * 0.36),
                bc.cgColor(alpha: 0.0)
            ] as CFArray
            ctx.saveGState()
            ctx.setBlendMode(.screen)
            if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 0.45, 1]) {
                ctx.drawRadialGradient(
                    grad,
                    startCenter: center, startRadius: 2,
                    endCenter: center, endRadius: size.width * 0.088,
                    options: []
                )
            }
            ctx.restoreGState()
        }

        // Subtle cool window light spill inside room during lightning strike
        if lightning > 0.02 {
            ctx.saveGState()
            ctx.setBlendMode(.screen)
            let spillCenter = CGPoint(x: 0.78 * size.width, y: 0.28 * size.height)
            let colors = [
                CGColor(red: 0.62, green: 0.80, blue: 1.0, alpha: lightning * 0.20),
                CGColor(red: 0.45, green: 0.68, blue: 1.0, alpha: 0.0)
            ] as CFArray
            if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 1]) {
                ctx.drawRadialGradient(
                    grad,
                    startCenter: spillCenter, startRadius: 10,
                    endCenter: spillCenter, endRadius: size.width * 0.52,
                    options: []
                )
            }
            ctx.restoreGState()
        }
    }

    // MARK: - Distant Apartment Building Windows

    private func drawApartmentLights(
        in ctx: CGContext,
        size: CGSize,
        project: SceneProject,
        time: Double,
        envelope: Double
    ) {
        ctx.saveGState()
        if let mask = windowGlassMask {
            clipWithTopDownMask(mask, in: ctx, size: size)
        }
        let col = project.apartmentLightsColor
        for (idx, normRect) in apartmentWindowsNorm.enumerated() {
            let freq = 0.25 + hash(idx * 19 + 3) * 0.45
            let phase = hash(idx * 29 + 7) * .pi * 2.0
            let wave = sin(time * freq + phase)
            let rect = CGRect(
                x: normRect.origin.x * size.width,
                y: normRect.origin.y * size.height,
                width: normRect.width * size.width,
                height: normRect.height * size.height
            )
            if wave > 0.15 {
                ctx.setBlendMode(.screen)
                let a = (wave - 0.15) * 0.58 * project.apartmentLightsActivity * envelope
                ctx.setFillColor(col.cgColor(alpha: a))
                ctx.fill(rect.insetBy(dx: -1.5, dy: -1.5))
            } else if wave < -0.45 && idx < 6 {
                ctx.setBlendMode(.normal)
                let a = (-wave - 0.45) * 0.68 * project.apartmentLightsActivity * envelope
                ctx.setFillColor(CGColor(red: 0.07, green: 0.13, blue: 0.26, alpha: a))
                ctx.fill(rect)
            }
        }
        ctx.restoreGState()
    }

    // MARK: - Pink Bunny Mug Rising Steam

    private func drawMugSteam(
        in ctx: CGContext,
        size: CGSize,
        project: SceneProject,
        time: Double,
        envelope: Double
    ) {
        guard project.mugSteamDensity > 0.01 else { return }
        ctx.saveGState()
        ctx.setBlendMode(.screen)
        let baseX = 0.774 * size.width
        let baseY = 0.638 * size.height
        let wispCount = Int(8 + project.mugSteamDensity * 18)
        let scale = size.width / 1024.0
        let sc = project.mugSteamColor

        for i in 0..<wispCount {
            let speed = (0.14 + hash(i * 13 + 5) * 0.12) * project.mugSteamSpeed
            let life = Self.positiveMod(hash(i * 17 + 9) + time * speed, 1.0)
            let rise = life * 0.175 * size.height
            let sway = sin(life * 5.2 + Double(i) * 1.4 + time * 1.2) * (6.0 + life * 18.0) * scale
            let xOff = (hash(i * 23 + 3) - 0.5) * 0.032 * size.width
            let cx = baseX + xOff + sway
            let cy = baseY - rise
            let radius = (8.0 + life * 24.0) * scale

            let fadeIn = min(1.0, life / 0.22)
            let fadeOut = max(0.0, 1.0 - (life - 0.25) / 0.75)
            let alpha = fadeIn * fadeOut * 0.16 * project.mugSteamDensity * envelope

            let colors = [
                sc.cgColor(alpha: alpha),
                sc.cgColor(alpha: 0.0)
            ] as CFArray
            if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 1]) {
                ctx.drawRadialGradient(
                    grad,
                    startCenter: CGPoint(x: cx, y: cy), startRadius: 1,
                    endCenter: CGPoint(x: cx, y: cy), endRadius: radius,
                    options: []
                )
            }
        }
        ctx.restoreGState()
    }

    // MARK: - Laptop Animated Code / Custom Screen Text & Glow

    private func drawLaptopAnimation(
        in ctx: CGContext,
        size: CGSize,
        project: SceneProject,
        time: Double,
        envelope: Double
    ) {
        let pts = laptopScreenNorm.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
        let codeCol = project.laptopCodeColor

        ctx.saveGState()
        let screenPath = CGMutablePath()
        addPolygon(laptopScreenNorm, to: screenPath, size: size)
        ctx.addPath(screenPath)
        ctx.clip()

        if project.laptopCustomTextEnabled {
            // Custom editor background & live scrolling user code/notes text!
            ctx.setFillColor(project.laptopBgColor.cgColor(alpha: 0.96 * envelope))
            ctx.fill(CGRect(x: 0.68 * size.width, y: 0.50 * size.height, width: 0.11 * size.width, height: 0.18 * size.height))

            let rawLines = project.laptopCustomText
                .components(separatedBy: .newlines)
                .filter { !$0.isEmpty }
            let lines = rawLines.isEmpty ? ["// Ready"] : rawLines
            let scale = size.width / 1024.0
            let fontSize = max(5.5, 6.8 * scale)
            let scroll = project.laptopAnimEnabled ? time * 0.55 * project.laptopScrollSpeed : 0.0

            let screenW = (pts[1].x - pts[0].x) * 0.86
            let totalRows = max(lines.count, 8)
            for rowIdx in 0..<totalRows {
                let lineText = lines[rowIdx % lines.count]
                let v = Self.positiveMod((Double(rowIdx) + scroll) / Double(totalRows), 1.0)
                let lx = pts[0].x + (pts[3].x - pts[0].x) * v + 4 * scale
                let ly = pts[0].y + (pts[3].y - pts[0].y) * v + 6 * scale
                drawTextLine(
                    lineText,
                    in: ctx,
                    at: CGPoint(x: lx, y: ly),
                    fontName: "Menlo-Regular",
                    fontSize: fontSize,
                    color: codeCol.cgColor(alpha: 0.92 * envelope),
                    alignment: .left,
                    maxWidth: screenW
                )
            }
        } else if project.laptopAnimEnabled {
            ctx.setBlendMode(.screen)
            ctx.setLineCap(.round)
            let scrollOffset = time * 14.0 * project.laptopScrollSpeed
            let lineCount = 16
            for i in 0..<lineCount {
                let v = Self.positiveMod(Double(i) / Double(lineCount) + (scrollOffset / 120.0), 1.0)
                let leftX = pts[0].x + (pts[3].x - pts[0].x) * v
                let leftY = pts[0].y + (pts[3].y - pts[0].y) * v
                let rightX = pts[1].x + (pts[2].x - pts[1].x) * v
                let rightY = pts[1].y + (pts[2].y - pts[1].y) * v

                let indent = 0.10 + hash(i * 11 + 2) * 0.16
                let lineLen = 0.22 + hash(i * 19 + 5) * 0.45
                let p0 = CGPoint(x: leftX + (rightX - leftX) * indent, y: leftY + (rightY - leftY) * indent)
                let p1 = CGPoint(
                    x: leftX + (rightX - leftX) * min(0.92, indent + lineLen),
                    y: leftY + (rightY - leftY) * min(0.92, indent + lineLen)
                )
                let glow = project.laptopScreenGlow * envelope
                let shade = i % 3 == 0 ? 1.0 : (i % 3 == 1 ? 0.85 : 0.72)
                ctx.setStrokeColor(codeCol.cgColor(alpha: 0.30 * glow * shade))
                ctx.setLineWidth(max(1.2, size.height * 0.0034))
                ctx.beginPath()
                ctx.move(to: p0)
                ctx.addLine(to: p1)
                ctx.strokePath()
            }
        }

        // Blinking code cursor
        if project.laptopAnimEnabled && sin(time * 5.2) > 0 {
            let cx = (pts[0].x + pts[2].x) * 0.5
            let cy = (pts[0].y + pts[2].y) * 0.52
            ctx.setFillColor(codeCol.cgColor(alpha: 0.85 * project.laptopScreenGlow * envelope))
            ctx.fill(CGRect(x: cx, y: cy, width: max(2, size.width * 0.0025), height: max(5, size.height * 0.012)))
        }
        ctx.restoreGState()

        // Screen glow spill on keyboard/desk using laptopCodeColor
        if project.laptopScreenGlow > 0.05 {
            ctx.saveGState()
            ctx.setBlendMode(.screen)
            let center = CGPoint(x: 0.72 * size.width, y: 0.63 * size.height)
            let colors = [
                codeCol.cgColor(alpha: 0.19 * project.laptopScreenGlow * envelope),
                codeCol.cgColor(alpha: 0.0)
            ] as CFArray
            if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 1]) {
                ctx.drawRadialGradient(
                    grad,
                    startCenter: center, startRadius: 4,
                    endCenter: center, endRadius: size.width * 0.115,
                    options: []
                )
            }
            ctx.restoreGState()
        }
    }

    // MARK: - Thread-Safe CoreText Helpers

    private func measureLineWidth(_ text: String, font: CTFont) -> CGFloat {
        let attrs: [CFString: Any] = [kCTFontAttributeName: font]
        let attrStr = CFAttributedStringCreate(kCFAllocatorDefault, text as CFString, attrs as CFDictionary)!
        let line = CTLineCreateWithAttributedString(attrStr)
        var a: CGFloat = 0, d: CGFloat = 0, l: CGFloat = 0
        return CGFloat(CTLineGetTypographicBounds(line, &a, &d, &l))
    }

    private func drawAttributedLine(
        _ attrStr: CFAttributedString,
        in ctx: CGContext,
        at point: CGPoint,
        alignment: CTTextAlignment,
        maxWidth: CGFloat? = nil
    ) {
        let line = CTLineCreateWithAttributedString(attrStr)
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        let lineWidth = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))

        let scaleX: CGFloat = {
            if let maxW = maxWidth, lineWidth > maxW, lineWidth > 0 {
                return maxW / lineWidth
            }
            return 1.0
        }()

        let drawWidth = lineWidth * scaleX
        let xOffset: CGFloat
        switch alignment {
        case .center: xOffset = -drawWidth * 0.5
        case .right:  xOffset = -drawWidth
        default:      xOffset = 0
        }

        ctx.saveGState()
        ctx.translateBy(x: point.x + xOffset, y: point.y)
        ctx.scaleBy(x: scaleX, y: -1)
        ctx.textMatrix = .identity
        ctx.textPosition = .zero
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    private func drawTextLine(
        _ text: String,
        in ctx: CGContext,
        at point: CGPoint,
        fontName: String,
        fontSize: CGFloat,
        color: CGColor,
        alignment: CTTextAlignment,
        maxWidth: CGFloat? = nil
    ) {
        guard !text.isEmpty else { return }
        let ctFont = CTFontCreateWithName(fontName as CFString, fontSize, nil)
        let attrs: [CFString: Any] = [
            kCTFontAttributeName: ctFont,
            kCTForegroundColorAttributeName: color
        ]
        let attrStr = CFAttributedStringCreate(kCFAllocatorDefault, text as CFString, attrs as CFDictionary)!
        drawAttributedLine(attrStr, in: ctx, at: point, alignment: alignment, maxWidth: maxWidth)
    }

    // MARK: - Timed Cinema Subtitles

    private func drawSubtitles(
        in ctx: CGContext,
        size: CGSize,
        project: SceneProject,
        time: Double,
        envelope: Double
    ) {
        guard let cue = project.activeSubtitle(at: time) else { return }
        let text = cue.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }

        let fadeSec = min(0.14, cue.duration * 0.2)
        var cueAlpha = 1.0
        if fadeSec > 0.001 {
            if time - cue.startTime < fadeSec {
                cueAlpha = min(cueAlpha, (time - cue.startTime) / fadeSec)
            }
            if cue.endTime - time < fadeSec {
                cueAlpha = min(cueAlpha, (cue.endTime - time) / fadeSec)
            }
        }
        let finalAlpha = max(0, min(1, cueAlpha * envelope))
        guard finalAlpha > 0.01 else { return }

        let scale = size.width / 1024.0
        let fontSize = CGFloat(project.subtitleFontSize) * scale
        let font = CTFontCreateWithName("HelveticaNeue-Medium" as CFString, fontSize, nil)
        let maxTextWidth = size.width * 0.80

        let words = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !words.isEmpty else { return }

        var wrappedLines: [(words: [String], startWordIndex: Int)] = []
        var currentWords: [String] = []
        var currentStartIdx = 0

        for (idx, word) in words.enumerated() {
            let candidate = (currentWords + [word]).joined(separator: " ")
            if !currentWords.isEmpty && measureLineWidth(candidate, font: font) > maxTextWidth {
                wrappedLines.append((currentWords, currentStartIdx))
                currentWords = [word]
                currentStartIdx = idx
            } else {
                currentWords.append(word)
            }
        }
        if !currentWords.isEmpty {
            wrappedLines.append((currentWords, currentStartIdx))
        }

        let lineWidths = wrappedLines.map { measureLineWidth($0.words.joined(separator: " "), font: font) }
        let widestLine = min(maxTextWidth, lineWidths.max() ?? 0)
        let lineHeight = fontSize * 1.32
        let padX = 20.0 * scale
        let padY = 11.0 * scale
        let boxW = widestLine + padX * 2.0
        let boxH = CGFloat(wrappedLines.count) * lineHeight + padY * 1.6
        let centerY = CGFloat(project.subtitleYPosition) * size.height
        let boxRect = CGRect(
            x: (size.width - boxW) * 0.5,
            y: min(size.height - boxH - 12 * scale, max(12 * scale, centerY - boxH * 0.5)),
            width: boxW,
            height: boxH
        )

        ctx.saveGState()
        ctx.setAlpha(CGFloat(finalAlpha))

        if project.subtitleBgOpacity > 0.02 {
            let pillPath = CGPath(roundedRect: boxRect, cornerWidth: 12 * scale, cornerHeight: 12 * scale, transform: nil)
            ctx.addPath(pillPath)
            ctx.setFillColor(project.subtitleBgColor.cgColor(alpha: project.subtitleBgOpacity))
            ctx.fillPath()

            ctx.addPath(pillPath)
            ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.14 * project.subtitleBgOpacity))
            ctx.setLineWidth(1.0 * scale)
            ctx.strokePath()
        }

        let progress = max(0, min(0.999, (time - cue.startTime) / max(0.1, cue.duration)))
        let activeWordIndex = Int(progress * Double(words.count))

        let baseTextColor = project.subtitleTextColor.cgColor(alpha: 0.98)
        let spokenPastColor = project.subtitleTextColor.cgColor(alpha: 0.82)
        let activeHighlightColor = project.subtitleHighlightColor.cgColor(alpha: 1.0)
        let shadowColor = CGColor(red: 0, green: 0, blue: 0, alpha: 0.85)

        for (lineIdx, entry) in wrappedLines.enumerated() {
            let lineStr = entry.words.joined(separator: " ")
            let baselineY = boxRect.minY + padY + CGFloat(lineIdx) * lineHeight + fontSize * 0.84

            drawTextLine(
                lineStr,
                in: ctx,
                at: CGPoint(x: size.width * 0.5 + 1.2 * scale, y: baselineY + 1.5 * scale),
                fontName: "HelveticaNeue-Medium",
                fontSize: fontSize,
                color: shadowColor,
                alignment: .center,
                maxWidth: maxTextWidth
            )

            let mutable = CFAttributedStringCreateMutable(kCFAllocatorDefault, 0)!
            var cursorUtf16 = 0
            for (wOffset, word) in entry.words.enumerated() {
                let globalWordIdx = entry.startWordIndex + wOffset
                let token = wOffset == 0 ? word : " " + word
                let wordColor: CGColor
                if project.subtitleHighlightWord {
                    if globalWordIdx == activeWordIndex {
                        wordColor = activeHighlightColor
                    } else if globalWordIdx < activeWordIndex {
                        wordColor = spokenPastColor
                    } else {
                        wordColor = baseTextColor
                    }
                } else {
                    wordColor = baseTextColor
                }
                let attrs: [CFString: Any] = [
                    kCTFontAttributeName: font,
                    kCTForegroundColorAttributeName: wordColor
                ]
                let piece = CFAttributedStringCreate(kCFAllocatorDefault, token as CFString, attrs as CFDictionary)!
                CFAttributedStringReplaceAttributedString(mutable, CFRange(location: cursorUtf16, length: 0), piece)
                cursorUtf16 += (token as NSString).length
            }

            drawAttributedLine(
                mutable,
                in: ctx,
                at: CGPoint(x: size.width * 0.5, y: baselineY),
                alignment: .center,
                maxWidth: maxTextWidth
            )
        }

        ctx.restoreGState()
    }

    // MARK: - Editable Wall Poster (Custom Text + Paper Color + Ink Color)

    private func drawCustomPoster(
        in ctx: CGContext,
        size: CGSize,
        project: SceneProject
    ) {
        let pts = posterQuadNorm.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
        ctx.saveGState()
        let path = CGMutablePath()
        addPolygon(posterQuadNorm, to: path, size: size)
        ctx.addPath(path)
        ctx.clip()

        let bg = project.posterBgColor
        let topCol = SceneColor(r: bg.r * 0.92, g: bg.g * 0.90, b: min(1.0, bg.b * 0.96))
        let botCol = SceneColor(r: min(1.0, bg.r * 1.04), g: min(1.0, bg.g * 1.02), b: bg.b * 0.96)
        let colors = [topCol.cgColor(alpha: 1.0), botCol.cgColor(alpha: 1.0)] as CFArray
        if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 1]) {
            ctx.drawLinearGradient(grad, start: pts[0], end: pts[2], options: [])
        }

        let cx = (pts[0].x + pts[1].x) * 0.5
        let cy = (pts[0].y + pts[3].y) * 0.5
        let posterW = pts[1].x - pts[0].x
        let posterH = pts[3].y - pts[0].y
        let fontSize = max(10, posterH * 0.135)
        let inkColor = project.posterTextColor.cgColor(alpha: 0.94)

        ctx.translateBy(x: cx, y: cy)
        ctx.concatenate(CGAffineTransform(a: 1, b: 0.13, c: 0, d: 1, tx: 0, ty: 0))

        let lines = [project.posterLine1, project.posterLine2, project.posterLine3]
        for (idx, line) in lines.enumerated() {
            let yPos = (-0.28 + CGFloat(idx) * 0.21) * posterH
            drawTextLine(
                line,
                in: ctx,
                at: CGPoint(x: 0, y: yPos),
                fontName: "MarkerFelt-Thin",
                fontSize: fontSize,
                color: inkColor,
                alignment: .center,
                maxWidth: posterW * 0.90
            )
        }
        drawTextLine(
            project.posterSymbol,
            in: ctx,
            at: CGPoint(x: 0, y: 0.36 * posterH),
            fontName: "HelveticaNeue",
            fontSize: fontSize * 1.25,
            color: inkColor,
            alignment: .center
        )

        ctx.restoreGState()
    }

    // MARK: - Floating Warm Dust Motes & Bokeh

    private func drawDustMotes(
        in ctx: CGContext,
        size: CGSize,
        project: SceneProject,
        time: Double,
        envelope: Double
    ) {
        guard project.dustMotesDensity > 0.01 else { return }
        ctx.saveGState()
        ctx.setBlendMode(.screen)
        let count = Int(14 + project.dustMotesDensity * 44)
        let scale = size.width / 1024.0
        let dc = project.dustMotesColor

        for i in 0..<count {
            let bx = 0.22 + hash(i * 13 + 7) * 0.65
            let by = 0.14 + hash(i * 19 + 11) * 0.68
            let speed = 0.25 + hash(i * 23 + 3) * 0.45
            let dx = sin(time * speed + Double(i) * 1.7) * 0.025
            let dy = cos(time * speed * 0.8 + Double(i) * 2.3) * 0.022
            let cx = (bx + dx) * size.width
            let cy = (by + dy) * size.height
            let r = CGFloat(2.0 + hash(i * 29 + 1) * 4.5) * scale
            let twinkle = 0.35 + 0.65 * (0.5 + 0.5 * sin(time * (1.2 + hash(i * 7)) + Double(i)))
            let alpha = twinkle * 0.40 * project.dustMotesDensity * envelope

            let colors = [dc.cgColor(alpha: alpha), dc.cgColor(alpha: 0.0)] as CFArray
            if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 1]) {
                ctx.drawRadialGradient(
                    grad,
                    startCenter: CGPoint(x: cx, y: cy), startRadius: 0,
                    endCenter: CGPoint(x: cx, y: cy), endRadius: r * 2.4,
                    options: []
                )
            }
        }
        ctx.restoreGState()
    }

    // MARK: - Vignette, Scanlines & Animated Film Grain

    private func drawVignetteAndFilmLook(
        in ctx: CGContext,
        size: CGSize,
        project: SceneProject,
        time: Double
    ) {
        if project.vignette > 0.01 {
            ctx.saveGState()
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let colors = [
                CGColor(red: 0.04, green: 0.03, blue: 0.08, alpha: 0.0),
                CGColor(red: 0.04, green: 0.03, blue: 0.08, alpha: project.vignette * 0.85)
            ] as CFArray
            if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.48, 1.0]) {
                ctx.drawRadialGradient(
                    grad,
                    startCenter: center, startRadius: size.width * 0.25,
                    endCenter: center, endRadius: hypot(size.width, size.height) * 0.56,
                    options: [.drawsAfterEndLocation]
                )
            }
            ctx.restoreGState()
        }

        if project.lofiScanlines > 0.01 {
            ctx.saveGState()
            ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: project.lofiScanlines * 0.36))
            let step = max(3.0, size.height / 180.0)
            var y: CGFloat = 0
            while y < size.height {
                ctx.fill(CGRect(x: 0, y: y, width: size.width, height: 1.0))
                y += step
            }
            ctx.restoreGState()
        }

        if project.filmGrain > 0.01, let tile = grainTile {
            ctx.saveGState()
            ctx.setBlendMode(.overlay)
            ctx.setAlpha(CGFloat(project.filmGrain * 0.22))
            let tileSize: CGFloat = 128.0 * max(1.0, size.width / 1024.0)
            let ox = CGFloat(Self.positiveMod(time * 47.0, Double(tileSize)))
            let oy = CGFloat(Self.positiveMod(time * 61.0, Double(tileSize)))
            var x = -ox
            while x < size.width {
                var y = -oy
                while y < size.height {
                    ctx.draw(tile, in: CGRect(x: x, y: y, width: tileSize, height: tileSize))
                    y += tileSize
                }
                x += tileSize
            }
            ctx.restoreGState()
        }
    }

    // MARK: - Study Video Overlay

    private func drawStudyOverlay(
        in ctx: CGContext,
        size: CGSize,
        project: SceneProject,
        time: Double,
        envelope: Double,
        voiceLevel: Float
    ) {
        let scale = size.width / 1024.0
        let pad = 20.0 * scale
        let boxW = 286.0 * scale
        let boxH = 58.0 * scale
        // Keep completely clear of BOTH the wall poster (top-left) AND bottom subtitles
        let originY = project.subtitlesEnabled ? (size.height - boxH - 122.0 * scale) : (size.height - boxH - pad)
        let rect = CGRect(x: pad, y: originY, width: boxW, height: boxH)

        ctx.saveGState()
        ctx.setAlpha(CGFloat(envelope))
        let path = CGPath(roundedRect: rect, cornerWidth: 14 * scale, cornerHeight: 14 * scale, transform: nil)
        ctx.addPath(path)
        ctx.setFillColor(CGColor(red: 0.06, green: 0.07, blue: 0.13, alpha: 0.72))
        ctx.fillPath()

        ctx.addPath(path)
        ctx.setStrokeColor(project.overlayAccentColor.cgColor(alpha: 0.35))
        ctx.setLineWidth(1.0 * scale)
        ctx.strokePath()

        let energy = max(0.18, Double(voiceLevel))
        ctx.setFillColor(project.overlayAccentColor.cgColor(alpha: 0.95))
        for i in 0..<4 {
            let wave = abs(sin(time * (4.5 + Double(i) * 0.9) + Double(i) * 1.1))
            let barH = (5.0 + wave * 18.0 * energy) * scale
            let bx = rect.minX + (16.0 + Double(i) * 5.5) * scale
            let by = rect.midY - barH * 0.5
            ctx.fill(CGRect(x: bx, y: by, width: 3.0 * scale, height: barH))
        }

        drawTextLine(
            project.overlayTitle,
            in: ctx,
            at: CGPoint(x: rect.minX + 46 * scale, y: rect.minY + 24 * scale),
            fontName: "HelveticaNeue-Medium",
            fontSize: 14.5 * scale,
            color: project.overlayTextColor.cgColor(alpha: 0.98),
            alignment: .left,
            maxWidth: boxW - 58 * scale
        )

        let subtitleText: String
        if project.showLiveTimer {
            let remaining = max(0, project.timerStartMinutes * 60 - Int(time))
            let mins = remaining / 60
            let secs = remaining % 60
            subtitleText = String(format: "%@  •  %02d:%02d", project.overlaySubtitle, mins, secs)
        } else {
            subtitleText = project.overlaySubtitle
        }
        drawTextLine(
            subtitleText,
            in: ctx,
            at: CGPoint(x: rect.minX + 46 * scale, y: rect.minY + 43 * scale),
            fontName: "Menlo-Regular",
            fontSize: 11.0 * scale,
            color: project.overlayTextColor.cgColor(alpha: 0.82),
            alignment: .left,
            maxWidth: boxW - 58 * scale
        )

        ctx.restoreGState()
    }

    // MARK: - CoreImage Color Grade & Soft Bloom

    private func applyColorGrading(to image: CGImage, project: SceneProject) -> CGImage? {
        let needsColor = abs(project.brightness) > 0.001
            || abs(project.contrast - 1.0) > 0.001
            || abs(project.saturation - 1.0) > 0.001
        let needsWarmth = abs(project.warmth) > 0.005
        let needsBloom = project.bloomStrength > 0.02
        guard needsColor || needsWarmth || needsBloom else { return image }

        var ciImage = CIImage(cgImage: image)
        let extent = ciImage.extent

        if needsColor, let colorControls = CIFilter(name: "CIColorControls") {
            colorControls.setValue(ciImage, forKey: kCIInputImageKey)
            colorControls.setValue(project.brightness, forKey: kCIInputBrightnessKey)
            colorControls.setValue(project.contrast, forKey: kCIInputContrastKey)
            colorControls.setValue(project.saturation, forKey: kCIInputSaturationKey)
            if let out = colorControls.outputImage { ciImage = out }
        }

        if needsWarmth, let temp = CIFilter(name: "CITemperatureAndTint") {
            temp.setValue(ciImage, forKey: kCIInputImageKey)
            let kelvin = max(3000.0, min(10_000.0, 6500.0 + project.warmth * 2600.0))
            temp.setValue(CIVector(x: kelvin, y: 0), forKey: "inputNeutral")
            temp.setValue(CIVector(x: 6500, y: 0), forKey: "inputTargetNeutral")
            if let out = temp.outputImage { ciImage = out }
        }

        if needsBloom, let bloom = CIFilter(name: "CIBloom") {
            bloom.setValue(ciImage, forKey: kCIInputImageKey)
            bloom.setValue(12.0, forKey: kCIInputRadiusKey)
            bloom.setValue(project.bloomStrength * 0.45, forKey: kCIInputIntensityKey)
            if let out = bloom.outputImage {
                ciImage = out.cropped(to: extent)
            }
        }

        return ciContext.createCGImage(ciImage, from: extent)
    }
}
