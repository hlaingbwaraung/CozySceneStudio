import CoreGraphics
import CoreImage
import CoreText
import Foundation

/// High-precision deterministic frame renderer for CozySceneStudio.
/// Fully thread-safe (no AppKit `NSGraphicsContext` calls) so identical frames render
/// safely on background preview queues and offline AVFoundation export threads,
/// with frame-accurate Scene, Voice-level, and Subtitle synchronization.
public final class SceneRenderer: @unchecked Sendable {
    private let ciContext: CIContext
    private let colorSpace = CGColorSpaceCreateDeviceRGB()
    private let grainTile: CGImage?

    // Exact normalized coordinates calibrated to Cozy_Rainy_Night_Study_Room.png (1024x576)
    private let leftPaneNorm: [CGPoint] = [
        CGPoint(x: 0.566, y: 0.024),
        CGPoint(x: 0.716, y: 0.000),
        CGPoint(x: 0.716, y: 0.548),
        CGPoint(x: 0.566, y: 0.530)
    ]

    private let rightPaneNorm: [CGPoint] = [
        CGPoint(x: 0.737, y: 0.000),
        CGPoint(x: 0.916, y: 0.000),
        CGPoint(x: 0.935, y: 0.145),
        CGPoint(x: 0.955, y: 0.295),
        CGPoint(x: 0.958, y: 0.345),
        CGPoint(x: 0.946, y: 0.455),
        CGPoint(x: 0.939, y: 0.568),
        CGPoint(x: 0.737, y: 0.552)
    ]

    private let laptopBezelNorm: [CGPoint] = [
        CGPoint(x: 0.703, y: 0.498),
        CGPoint(x: 0.783, y: 0.500),
        CGPoint(x: 0.751, y: 0.676),
        CGPoint(x: 0.681, y: 0.653)
    ]

    private let deskLampBarNorm: [CGPoint] = [
        CGPoint(x: 0.542, y: 0.332),
        CGPoint(x: 0.635, y: 0.296),
        CGPoint(x: 0.639, y: 0.320),
        CGPoint(x: 0.545, y: 0.354)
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

    /// Deterministic hash in [0, 1) for seamless repeatable particles.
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

    /// Computes lightning cycle period in seconds for a given project.
    public static func lightningPeriod(project: SceneProject) -> Double {
        max(3.5, 16.0 - project.lightningFrequency * 11.5)
    }

    /// Computes instantaneous lightning flash brightness in [0, 1] at timestamp `time`.
    /// First strike occurs ~2.2s into the clip so video starts calm rather than flashing on frame 0.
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

    /// Computes realistic rolling thunder envelope in [0, 1] tightly synced 0.18s after each lightning strike,
    /// decaying smoothly over ~2.2 seconds so thunder always matches the visible flash!
    public static func thunderEnvelope(at time: Double, project: SceneProject) -> Double {
        guard project.lightningEnabled, project.lightningFrequency > 0.01, time >= 0 else { return 0 }
        let period = lightningPeriod(project: project)
        let offsetTime = time - 2.38 // 0.18s acoustic lag after the 2.2s lightning strike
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

    /// Computes the live camera transform parameters so viewport overlays (hotspot pins)
    /// stay 100% glued to the underlying scene objects while camera motion runs.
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

    /// Renders a single CGImage frame at `time` (seconds) at target `size`.
    /// Pass `voiceLevel` (0...1) from `VoiceAudioTrack.level(at: time)` for audio-reactive UI elements.
    public func renderFrame(
        baseImage: CGImage,
        project: SceneProject,
        time: Double,
        size: CGSize,
        voiceLevel: Float = 0.0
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

        // 1. Camera Motion Transform (subtle breathing zoom + gentle pan)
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

        // Draw base artwork (locally un-flip so CGContext.draw renders right-side up)
        ctx.saveGState()
        ctx.translateBy(x: 0, y: renderSize.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(baseImage, in: CGRect(origin: .zero, size: renderSize))
        ctx.restoreGState()

        // 2. Wall Poster Custom Text Overlay
        if project.customPosterEnabled {
            drawCustomPoster(in: ctx, size: renderSize, project: project)
        }

        // 3. Distant Apartment Building Twinkling Lights
        let lightEnv = project.trackEnvelope("lighting", normalizedTime: u)
        if project.apartmentLightsEnabled && lightEnv > 0.001 {
            drawApartmentLights(in: ctx, size: renderSize, project: project, time: clampedTime, envelope: lightEnv)
        }

        // 4. Strictly Masked Window Rain, Glass Droplets, Mist & Lightning
        let rainEnv = project.trackEnvelope("rain", normalizedTime: u)
        let lightning = rainEnv > 0.001 ? Self.lightningIntensity(at: clampedTime, project: project) * rainEnv : 0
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

        // 5. Laptop Animated Code Screen & Soft Screen Glow
        let laptopEnv = project.trackEnvelope("laptop", normalizedTime: u)
        if project.laptopAnimEnabled && laptopEnv > 0.001 {
            drawLaptopAnimation(in: ctx, size: renderSize, project: project, time: clampedTime, envelope: laptopEnv)
        }

        // 6. Desk Lamp & Bunny Nightlight Glows + Lightning Room Spill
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

        // 7. Rising Hot Steam from Pink Bunny Mug
        let steamEnv = project.trackEnvelope("steam", normalizedTime: u)
        if project.mugSteamEnabled && steamEnv > 0.001 {
            drawMugSteam(in: ctx, size: renderSize, project: project, time: clampedTime, envelope: steamEnv)
        }

        // 8. Floating Warm Dust Motes & Bokeh
        let dustEnv = project.trackEnvelope("particles", normalizedTime: u)
        if project.dustMotesEnabled && dustEnv > 0.001 {
            drawDustMotes(in: ctx, size: renderSize, project: project, time: clampedTime, envelope: dustEnv)
        }

        ctx.restoreGState() // End camera transform

        // 9. Post-Processing: Vignette, Scanlines & Film Grain
        drawVignetteAndFilmLook(in: ctx, size: renderSize, project: project, time: clampedTime)

        // 10. Study Video Overlay (audio-reactive EQ bars + timer; auto-positioned away from subtitles)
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

        // 11. Timed Cinema Subtitles (100% synced to master timestamp & voice cue duration)
        let subEnv = project.trackEnvelope("subtitles", normalizedTime: u)
        if project.subtitlesEnabled && subEnv > 0.001 {
            drawSubtitles(in: ctx, size: renderSize, project: project, time: clampedTime, envelope: subEnv)
        }

        guard let rawImage = ctx.makeImage() else { return nil }
        return applyColorGrading(to: rawImage, project: project) ?? rawImage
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

    private func buildForegroundWindowCutoutPath(size: CGSize) -> CGMutablePath {
        let cutoutPath = CGMutablePath()
        addPolygon(laptopBezelNorm, to: cutoutPath, size: size)
        addPolygon(deskLampBarNorm, to: cutoutPath, size: size)
        // Bunny nightlight silhouette
        cutoutPath.addEllipse(in: CGRect(
            x: 0.540 * size.width, y: 0.468 * size.height,
            width: 0.048 * size.width, height: 0.114 * size.height
        ))
        // Plant pot & leafy crown silhouette
        cutoutPath.addRect(CGRect(
            x: 0.646 * size.width, y: 0.515 * size.height,
            width: 0.050 * size.width, height: 0.075 * size.height
        ))
        cutoutPath.addEllipse(in: CGRect(
            x: 0.618 * size.width, y: 0.375 * size.height,
            width: 0.095 * size.width, height: 0.145 * size.height
        ))
        return cutoutPath
    }

    // MARK: - Window Rain & Lightning (Zero-Leak Screen-Blended Transparency Layers)

    private func drawWindowRainAndStorm(
        in ctx: CGContext,
        size: CGSize,
        project: SceneProject,
        time: Double,
        lightning: Double,
        envelope: Double
    ) {
        ctx.saveGState()

        let windowPath = CGMutablePath()
        addPolygon(leftPaneNorm, to: windowPath, size: size)
        addPolygon(rightPaneNorm, to: windowPath, size: size)
        ctx.addPath(windowPath)
        ctx.clip()

        let cutoutPath = buildForegroundWindowCutoutPath(size: size)

        // Pass 1: Cool night-sky tint (normal blend layer with clean foreground cutout)
        if project.nightBlueBoost > 0.01 {
            ctx.saveGState()
            ctx.setAlpha(CGFloat(envelope))
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            ctx.setFillColor(CGColor(red: 0.06, green: 0.18, blue: 0.48, alpha: project.nightBlueBoost * 0.36))
            ctx.fill(CGRect(x: 0.55 * size.width, y: 0, width: 0.45 * size.width, height: 0.60 * size.height))
            ctx.setBlendMode(.clear)
            ctx.addPath(cutoutPath)
            ctx.fillPath()
            ctx.endTransparencyLayer()
            ctx.restoreGState()
        }

        // Pass 2: Additive Screen layer for mist, lightning flash, rain streaks, and glass droplets
        ctx.saveGState()
        ctx.setBlendMode(.screen)
        ctx.setAlpha(CGFloat(envelope))
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)

        if project.glassMist > 0.01 {
            let colors = [
                CGColor(red: 0.60, green: 0.78, blue: 1.0, alpha: project.glassMist * 0.32),
                CGColor(red: 0.35, green: 0.55, blue: 0.85, alpha: 0.0)
            ] as CFArray
            if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 1]) {
                ctx.drawLinearGradient(
                    grad,
                    start: CGPoint(x: 0.75 * size.width, y: 0.57 * size.height),
                    end: CGPoint(x: 0.75 * size.width, y: 0.20 * size.height),
                    options: []
                )
            }
        }

        if lightning > 0.01 {
            ctx.setFillColor(CGColor(red: 0.80, green: 0.90, blue: 1.0, alpha: lightning * 0.65))
            ctx.fill(CGRect(x: 0.55 * size.width, y: 0, width: 0.45 * size.width, height: 0.60 * size.height))
        }

        ctx.setLineCap(.round)
        let rainCount = Int(65 + project.rainIntensity * 230)
        let windDX = tan(project.rainWindAngle)
        let scaleFactor = size.width / 1024.0

        for i in 0..<rainCount {
            let depth = 0.35 + hash(i * 11 + 3) * 0.95
            let baseX = 0.55 + hash(i * 17 + 7) * 0.44
            let speed = (0.55 + depth * 0.85) * project.rainSpeed
            let phase = Self.positiveMod(hash(i * 23 + 13) + time * speed, 1.0)
            let y = phase * 0.62 - 0.04
            let x = baseX + y * windDX * 0.62

            let len = (0.018 + depth * 0.032) * size.height
            let p0 = CGPoint(x: x * size.width, y: y * size.height)
            let p1 = CGPoint(x: p0.x + windDX * len, y: p0.y + len)

            let alpha = min(0.85, (0.14 + depth * 0.28) * project.rainIntensity * (1.0 + lightning * 0.68))
            ctx.setStrokeColor(CGColor(red: 0.76, green: 0.89, blue: 1.0, alpha: alpha))
            ctx.setLineWidth(CGFloat(0.65 + depth * 1.05) * scaleFactor)
            ctx.beginPath()
            ctx.move(to: p0)
            ctx.addLine(to: p1)
            ctx.strokePath()
        }

        if project.glassDropsEnabled && project.glassDropsDensity > 0.02 {
            let dropCount = Int(24 + project.glassDropsDensity * 96)
            for i in 0..<dropCount {
                let startX = 0.566 + hash(i * 31 + 19) * 0.39
                let slideSpeed = (0.035 + hash(i * 37 + 29) * 0.095) * project.rainSpeed
                let rawT = Self.positiveMod(hash(i * 41 + 5) + time * slideSpeed, 1.0)
                let wobble = sin(rawT * 24.0 + Double(i)) * 0.0022
                let x = (startX + wobble) * size.width
                let y = rawT * 0.56 * size.height
                let r = CGFloat(1.15 + hash(i * 43 + 11) * 2.1) * scaleFactor

                ctx.setStrokeColor(CGColor(red: 0.72, green: 0.88, blue: 1.0, alpha: 0.16))
                ctx.setLineWidth(r * 0.65)
                ctx.beginPath()
                ctx.move(to: CGPoint(x: x, y: max(0, y - r * 14)))
                ctx.addLine(to: CGPoint(x: x, y: y))
                ctx.strokePath()

                ctx.setFillColor(CGColor(red: 0.88, green: 0.96, blue: 1.0, alpha: 0.60))
                ctx.fillEllipse(in: CGRect(x: x - r, y: y - r * 1.3, width: r * 2, height: r * 2.6))
            }
        }

        // Punch out foreground objects overlapping the window
        ctx.setBlendMode(.clear)
        ctx.addPath(cutoutPath)
        ctx.fillPath()

        ctx.endTransparencyLayer()
        ctx.restoreGState()

        ctx.restoreGState()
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
        // Desk Lamp Glow (subtle gentle warmth boost synced softly when voice speaks)
        if project.deskLampEnabled && project.deskLampIntensity > 0.01 && envelope > 0.001 {
            let flicker = 1.0 - project.deskLampFlicker * 0.14 * (0.5 + 0.5 * sin(time * 7.3) * cos(time * 3.1))
            let voiceLift = 1.0 + Double(voiceLevel) * 0.08
            let strength = project.deskLampIntensity * flicker * envelope * voiceLift
            let warmG = 0.90 - project.deskLampWarmth * 0.18
            let warmB = 0.70 - project.deskLampWarmth * 0.43

            ctx.saveGState()
            ctx.setBlendMode(.screen)

            let barCenter = CGPoint(x: 0.589 * size.width, y: 0.324 * size.height)
            let colors = [
                CGColor(red: 1.0, green: warmG, blue: warmB, alpha: min(0.65, 0.44 * strength)),
                CGColor(red: 1.0, green: warmG * 0.88, blue: warmB * 0.65, alpha: min(0.28, 0.15 * strength)),
                CGColor(red: 1.0, green: 0.70, blue: 0.30, alpha: 0.0)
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

        // Bunny Nightlight Breathing Pulse
        if project.bunnyLampEnabled && project.bunnyLampPulse > 0.01 && envelope > 0.001 {
            let pulse = 0.55 + 0.45 * sin(time * 2.1 * project.bunnyLampSpeed)
            let alpha = min(0.60, (0.14 + 0.25 * pulse + Double(voiceLevel) * 0.08) * project.bunnyLampPulse * envelope)
            let center = CGPoint(x: 0.564 * size.width, y: 0.538 * size.height)
            let colors = [
                CGColor(red: 1.0, green: 0.91, blue: 0.52, alpha: alpha),
                CGColor(red: 1.0, green: 0.74, blue: 0.28, alpha: alpha * 0.36),
                CGColor(red: 1.0, green: 0.65, blue: 0.20, alpha: 0.0)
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

        // Subtle cool room spill during lightning flash
        if lightning > 0.02 {
            ctx.saveGState()
            ctx.setBlendMode(.screen)
            let spillCenter = CGPoint(x: 0.78 * size.width, y: 0.28 * size.height)
            let colors = [
                CGColor(red: 0.62, green: 0.80, blue: 1.0, alpha: lightning * 0.24),
                CGColor(red: 0.45, green: 0.68, blue: 1.0, alpha: 0.0)
            ] as CFArray
            if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 1]) {
                ctx.drawRadialGradient(
                    grad,
                    startCenter: spillCenter, startRadius: 10,
                    endCenter: spillCenter, endRadius: size.width * 0.68,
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
                ctx.setFillColor(CGColor(red: 1.0, green: 0.83, blue: 0.46, alpha: a))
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
                CGColor(red: 1.0, green: 0.96, blue: 0.94, alpha: alpha),
                CGColor(red: 1.0, green: 0.94, blue: 0.92, alpha: 0.0)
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

    // MARK: - Laptop Animated Code Lines & Glow

    private func drawLaptopAnimation(
        in ctx: CGContext,
        size: CGSize,
        project: SceneProject,
        time: Double,
        envelope: Double
    ) {
        let pts = laptopScreenNorm.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }

        ctx.saveGState()
        let screenPath = CGMutablePath()
        addPolygon(laptopScreenNorm, to: screenPath, size: size)
        ctx.addPath(screenPath)
        ctx.clip()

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
            let huePick = i % 3
            let color: CGColor = huePick == 0
                ? CGColor(red: 0.45, green: 0.78, blue: 1.0, alpha: 0.26 * glow)
                : huePick == 1
                ? CGColor(red: 0.75, green: 0.62, blue: 1.0, alpha: 0.24 * glow)
                : CGColor(red: 0.45, green: 0.95, blue: 0.78, alpha: 0.22 * glow)
            ctx.setStrokeColor(color)
            ctx.setLineWidth(max(1.2, size.height * 0.0034))
            ctx.beginPath()
            ctx.move(to: p0)
            ctx.addLine(to: p1)
            ctx.strokePath()
        }

        if sin(time * 5.2) > 0 {
            let cx = (pts[0].x + pts[2].x) * 0.5
            let cy = (pts[0].y + pts[2].y) * 0.52
            ctx.setFillColor(CGColor(red: 0.65, green: 0.90, blue: 1.0, alpha: 0.78 * project.laptopScreenGlow * envelope))
            ctx.fill(CGRect(x: cx, y: cy, width: max(2, size.width * 0.0025), height: max(5, size.height * 0.012)))
        }
        ctx.restoreGState()

        if project.laptopScreenGlow > 0.05 {
            ctx.saveGState()
            ctx.setBlendMode(.screen)
            let center = CGPoint(x: 0.72 * size.width, y: 0.63 * size.height)
            let colors = [
                CGColor(red: 0.45, green: 0.68, blue: 1.0, alpha: 0.18 * project.laptopScreenGlow * envelope),
                CGColor(red: 0.40, green: 0.60, blue: 1.0, alpha: 0.0)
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

    // MARK: - Timed Cinema Subtitles (Synced Word-by-Word with Voice & Timeline)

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

        // Smooth fade-in and fade-out at cue boundaries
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

        // Word-wrap into balanced lines while preserving global word index for karaoke highlight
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

        // Translucent dark cinema subtitle pill
        if project.subtitleBgOpacity > 0.02 {
            let pillPath = CGPath(
                roundedRect: boxRect,
                cornerWidth: 12 * scale,
                cornerHeight: 12 * scale,
                transform: nil
            )
            ctx.addPath(pillPath)
            ctx.setFillColor(CGColor(red: 0.04, green: 0.05, blue: 0.10, alpha: project.subtitleBgOpacity))
            ctx.fillPath()

            ctx.addPath(pillPath)
            ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.14 * project.subtitleBgOpacity))
            ctx.setLineWidth(1.0 * scale)
            ctx.strokePath()
        }

        // Determine active spoken word index synced to cue progress
        let progress = max(0, min(0.999, (time - cue.startTime) / max(0.1, cue.duration)))
        let activeWordIndex = Int(progress * Double(words.count))

        let whiteColor = CGColor(red: 0.98, green: 0.98, blue: 1.0, alpha: 0.98)
        let spokenPastColor = CGColor(red: 0.84, green: 0.92, blue: 1.0, alpha: 0.95)
        let activeHighlightColor = CGColor(red: 1.0, green: 0.86, blue: 0.42, alpha: 1.0)
        let shadowColor = CGColor(red: 0, green: 0, blue: 0, alpha: 0.85)

        for (lineIdx, entry) in wrappedLines.enumerated() {
            let lineStr = entry.words.joined(separator: " ")
            let baselineY = boxRect.minY + padY + CGFloat(lineIdx) * lineHeight + fontSize * 0.84

            // Crisp drop shadow for contrast even with transparent background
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

            // Foreground text with optional active spoken word highlight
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
                        wordColor = whiteColor
                    }
                } else {
                    wordColor = whiteColor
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

    // MARK: - Editable Wall Poster (Thread-Safe CoreText + Wall Perspective Skew)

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

        let colors = [
            CGColor(red: 0.87, green: 0.82, blue: 0.86, alpha: 1.0),
            CGColor(red: 0.96, green: 0.89, blue: 0.85, alpha: 1.0)
        ] as CFArray
        if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 1]) {
            ctx.drawLinearGradient(grad, start: pts[0], end: pts[2], options: [])
        }

        let cx = (pts[0].x + pts[1].x) * 0.5
        let cy = (pts[0].y + pts[3].y) * 0.5
        let posterW = pts[1].x - pts[0].x
        let posterH = pts[3].y - pts[0].y
        let fontSize = max(10, posterH * 0.135)
        let inkColor = CGColor(red: 0.17, green: 0.14, blue: 0.22, alpha: 0.92)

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

            let colors = [
                CGColor(red: 1.0, green: 0.92, blue: 0.70, alpha: alpha),
                CGColor(red: 1.0, green: 0.82, blue: 0.48, alpha: 0.0)
            ] as CFArray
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

    // MARK: - Study Video Overlay (Audio-Reactive & Auto-Positioned Away From Subtitles)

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
        let boxW = 304.0 * scale
        let boxH = 66.0 * scale
        // Automatically move Study Badge to top-left when bottom subtitles are enabled so they never collide!
        let originY = project.subtitlesEnabled ? pad : (size.height - boxH - pad)
        let rect = CGRect(x: pad, y: originY, width: boxW, height: boxH)

        ctx.saveGState()
        ctx.setAlpha(CGFloat(envelope))
        let path = CGPath(roundedRect: rect, cornerWidth: 14 * scale, cornerHeight: 14 * scale, transform: nil)
        ctx.addPath(path)
        ctx.setFillColor(CGColor(red: 0.06, green: 0.07, blue: 0.13, alpha: 0.72))
        ctx.fillPath()

        ctx.addPath(path)
        ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.18))
        ctx.setLineWidth(1.0 * scale)
        ctx.strokePath()

        // Audio-reactive waveform bars driven by actual voice energy + ambient rain rhythm
        let energy = max(0.18, Double(voiceLevel))
        ctx.setFillColor(CGColor(red: 0.22, green: 0.74, blue: 0.97, alpha: 0.95))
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
            at: CGPoint(x: rect.minX + 46 * scale, y: rect.minY + 27 * scale),
            fontName: "HelveticaNeue-Medium",
            fontSize: 15 * scale,
            color: CGColor(red: 1, green: 1, blue: 1, alpha: 0.98),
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
            at: CGPoint(x: rect.minX + 46 * scale, y: rect.minY + 48 * scale),
            fontName: "Menlo-Regular",
            fontSize: 11.5 * scale,
            color: CGColor(red: 0.88, green: 0.91, blue: 0.95, alpha: 0.88),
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
