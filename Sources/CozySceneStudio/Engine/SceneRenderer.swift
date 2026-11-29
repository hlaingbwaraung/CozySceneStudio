import AppKit
import CoreGraphics
import CoreImage
import Foundation

/// High-precision deterministic frame renderer for CozySceneStudio.
/// Renders identical frames at any timestamp `time` for both live 60fps macOS preview
/// and offline AVFoundation MP4/MOV video export.
final class SceneRenderer {
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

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

    /// Deterministic hash in [0, 1) for seamless repeatable particles
    private func hash(_ n: Int) -> Double {
        var x = UInt64(bitPattern: Int64(n &* 374761393 &+ 668265263))
        x = (x ^ (x >> 13)) &* 1274126177
        x = x ^ (x >> 16)
        return Double(x % 100_000) / 100_000.0
    }

    /// Computes instantaneous lightning flash brightness in [0, 1] at timestamp `time`.
    static func lightningIntensity(at time: Double, project: SceneProject) -> Double {
        guard project.lightningEnabled, project.lightningFrequency > 0.01 else { return 0 }
        let period = max(3.5, 16.0 - project.lightningFrequency * 11.5)
        let phase = time.truncatingRemainder(dividingBy: period)
        // Double-peak realistic sheet lightning
        if phase < 0.09 {
            return sin((phase / 0.09) * .pi) * 0.95
        } else if phase > 0.14 && phase < 0.30 {
            return sin(((phase - 0.14) / 0.16) * .pi) * 0.65
        }
        return 0
    }

    /// Renders a single CGImage frame at `time` (seconds) at target `size`.
    func renderFrame(
        baseImage: CGImage,
        project: SceneProject,
        time: Double,
        size: CGSize
    ) -> CGImage? {
        let width = Int(size.width)
        let height = Int(size.height)
        guard width > 0, height > 0 else { return nil }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        // Flip to top-left origin to match standard image/UI coordinates
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)

        let u = project.duration > 0 ? (time.truncatingRemainder(dividingBy: project.duration)) / project.duration : 0
        let loopAngle = u * .pi * 2.0

        // 1. Camera Motion Transform (subtle breathing zoom + gentle pan)
        ctx.saveGState()
        if project.cameraEnabled && project.isTrackActive("camera", normalizedTime: u) {
            let zoomWave = project.loopSeamless ? (0.5 - 0.5 * cos(loopAngle)) : sin(time * 0.35) * 0.5 + 0.5
            let scale = 1.0 + project.cameraZoomAmount * zoomWave
            let panX = sin(loopAngle) * project.cameraPanX * size.width
            let panY = cos(loopAngle * 0.5) * project.cameraPanY * size.height

            ctx.translateBy(x: size.width * 0.5 + panX, y: size.height * 0.5 + panY)
            ctx.scaleBy(x: scale, y: scale)
            ctx.translateBy(x: -size.width * 0.5, y: -size.height * 0.5)
        }

        // Draw base image (CoreGraphics draws CGImage upside down in flipped context, so re-flip locally)
        ctx.saveGState()
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(baseImage, in: CGRect(origin: .zero, size: size))
        ctx.restoreGState()

        // 2. Wall Poster Custom Text Overlay
        if project.customPosterEnabled {
            drawCustomPoster(in: ctx, size: size, project: project)
        }

        // 3. Distant Apartment Building Twinkling Lights
        if project.apartmentLightsEnabled && project.isTrackActive("lighting", normalizedTime: u) {
            drawApartmentLights(in: ctx, size: size, project: project, time: time)
        }

        // 4. Masked Window Rain, Glass Droplets, Mist & Lightning
        let lightning = project.isTrackActive("rain", normalizedTime: u)
            ? Self.lightningIntensity(at: time, project: project) : 0
        if project.rainEnabled && project.isTrackActive("rain", normalizedTime: u) {
            drawWindowRainAndStorm(in: ctx, size: size, project: project, time: time, lightning: lightning)
        }

        // 5. Laptop Animated Code Screen & Soft Screen Glow
        if project.laptopAnimEnabled && project.isTrackActive("laptop", normalizedTime: u) {
            drawLaptopAnimation(in: ctx, size: size, project: project, time: time)
        }

        // 6. Desk Lamp & Bunny Nightlight Glows
        if project.isTrackActive("lighting", normalizedTime: u) {
            drawRoomLighting(in: ctx, size: size, project: project, time: time, lightning: lightning)
        }

        // 7. Rising Hot Steam from Pink Bunny Mug
        if project.mugSteamEnabled && project.isTrackActive("steam", normalizedTime: u) {
            drawMugSteam(in: ctx, size: size, project: project, time: time)
        }

        // 8. Floating Warm Dust Motes & Bokeh
        if project.dustMotesEnabled && project.isTrackActive("particles", normalizedTime: u) {
            drawDustMotes(in: ctx, size: size, project: project, time: time)
        }

        ctx.restoreGState() // End camera transform

        // 9. Post-Processing: Vignette, Scanlines & Film Grain
        drawVignetteAndFilmLook(in: ctx, size: size, project: project, time: time)

        // 10. Study Video Overlay (Title / Pomodoro Clock)
        if project.overlayEnabled && project.isTrackActive("overlay", normalizedTime: u) {
            drawStudyOverlay(in: ctx, size: size, project: project, time: time)
        }

        guard let rawImage = ctx.makeImage() else { return nil }
        return applyColorGrading(to: rawImage, project: project)
    }

    // MARK: - Window Rain & Lightning

    private func buildWindowClipPath(size: CGSize) -> CGMutablePath {
        let path = CGMutablePath()
        let addPoly: ([CGPoint]) -> Void = { pts in
            guard let first = pts.first else { return }
            path.move(to: CGPoint(x: first.x * size.width, y: first.y * size.height))
            for p in pts.dropFirst() {
                path.addLine(to: CGPoint(x: p.x * size.width, y: p.y * size.height))
            }
            path.closeSubpath()
        }

        addPoly(leftPaneNorm)
        addPoly(rightPaneNorm)
        // Even-odd punch-outs for foreground objects overlapping the lower window pane
        addPoly(laptopBezelNorm)
        // Bunny silhouette cutout
        path.addEllipse(in: CGRect(
            x: 0.542 * size.width, y: 0.468 * size.height,
            width: 0.045 * size.width, height: 0.112 * size.height
        ))
        // Desk lamp horizontal bar cutout
        path.addRoundedRect(
            in: CGRect(x: 0.540 * size.width, y: 0.305 * size.height, width: 0.098 * size.width, height: 0.036 * size.height),
            cornerWidth: 6, cornerHeight: 6
        )
        // Plant pot cutout
        path.addRect(CGRect(
            x: 0.646 * size.width, y: 0.515 * size.height,
            width: 0.050 * size.width, height: 0.075 * size.height
        ))
        return path
    }

    private func drawWindowRainAndStorm(
        in ctx: CGContext,
        size: CGSize,
        project: SceneProject,
        time: Double,
        lightning: Double
    ) {
        ctx.saveGState()
        let clipPath = buildWindowClipPath(size: size)
        ctx.addPath(clipPath)
        ctx.clip(using: .evenOdd)

        // Subtle cool blue night atmosphere / condensation mist
        if project.nightBlueBoost > 0.01 {
            ctx.setBlendMode(.multiply)
            ctx.setFillColor(CGColor(red: 0.72, green: 0.85, blue: 1.0, alpha: project.nightBlueBoost * 0.45))
            ctx.fill(CGRect(x: 0.55 * size.width, y: 0, width: 0.45 * size.width, height: 0.60 * size.height))
        }

        if project.glassMist > 0.01 {
            ctx.setBlendMode(.screen)
            let colors = [
                CGColor(red: 0.55, green: 0.72, blue: 0.95, alpha: project.glassMist * 0.28),
                CGColor(red: 0.35, green: 0.55, blue: 0.85, alpha: 0.0)
            ] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                ctx.drawLinearGradient(
                    grad,
                    start: CGPoint(x: 0.75 * size.width, y: 0.56 * size.height),
                    end: CGPoint(x: 0.75 * size.width, y: 0.20 * size.height),
                    options: []
                )
            }
        }

        // Lightning sheet flash outside the window
        if lightning > 0.01 {
            ctx.setBlendMode(.screen)
            ctx.setFillColor(CGColor(red: 0.78, green: 0.89, blue: 1.0, alpha: lightning * 0.62))
            ctx.fill(CGRect(x: 0.55 * size.width, y: 0, width: 0.45 * size.width, height: 0.60 * size.height))
        }

        // Animated falling rain streaks (far + near depth layers)
        ctx.setBlendMode(.screen)
        let rainCount = Int(60 + project.rainIntensity * 220)
        let windDX = tan(project.rainWindAngle)

        for i in 0..<rainCount {
            let depth = 0.4 + hash(i * 11 + 3) * 0.9
            let baseX = 0.55 + hash(i * 17 + 7) * 0.43
            let speed = (0.55 + depth * 0.85) * project.rainSpeed
            let phase = (hash(i * 23 + 13) + time * speed).truncatingRemainder(dividingBy: 1.0)
            let y = phase * 0.62 - 0.04
            let x = baseX + y * windDX * 0.65

            let len = (0.018 + depth * 0.032) * size.height
            let p0 = CGPoint(x: x * size.width, y: y * size.height)
            let p1 = CGPoint(x: p0.x + windDX * len, y: p0.y + len)

            let alpha = (0.14 + depth * 0.28) * project.rainIntensity * (1.0 + lightning * 0.65)
            ctx.setStrokeColor(CGColor(red: 0.76, green: 0.89, blue: 1.0, alpha: min(0.85, alpha)))
            ctx.setLineWidth(CGFloat(0.6 + depth * 1.1) * (size.width / 1024.0))
            ctx.beginPath()
            ctx.move(to: p0)
            ctx.addLine(to: p1)
            ctx.strokePath()
        }

        // Sliding raindrop beads & trails on window glass
        if project.glassDropsEnabled && project.glassDropsDensity > 0.02 {
            let dropCount = Int(25 + project.glassDropsDensity * 95)
            let scaleFactor = size.width / 1024.0
            for i in 0..<dropCount {
                let startX = 0.565 + hash(i * 31 + 19) * 0.39
                let slideSpeed = (0.035 + hash(i * 37 + 29) * 0.095) * project.rainSpeed
                // Stuttery organic drop sliding
                let rawT = (hash(i * 41 + 5) + time * slideSpeed).truncatingRemainder(dividingBy: 1.0)
                let wobble = sin(rawT * 24.0 + Double(i)) * 0.0022
                let x = (startX + wobble) * size.width
                let y = rawT * 0.56 * size.height
                let r = CGFloat(1.1 + hash(i * 43 + 11) * 2.2) * scaleFactor

                // Thin moisture trail behind droplet
                ctx.setStrokeColor(CGColor(red: 0.72, green: 0.88, blue: 1.0, alpha: 0.16))
                ctx.setLineWidth(r * 0.65)
                ctx.beginPath()
                ctx.move(to: CGPoint(x: x, y: max(0, y - r * 14)))
                ctx.addLine(to: CGPoint(x: x, y: y))
                ctx.strokePath()

                // Specular droplet head
                ctx.setFillColor(CGColor(red: 0.86, green: 0.95, blue: 1.0, alpha: 0.55))
                ctx.fillEllipse(in: CGRect(x: x - r, y: y - r * 1.25, width: r * 2, height: r * 2.5))
            }
        }

        ctx.restoreGState()
    }

    // MARK: - Room Lighting & Glows

    private func drawRoomLighting(
        in ctx: CGContext,
        size: CGSize,
        project: SceneProject,
        time: Double,
        lightning: Double
    ) {
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        // Desk Lamp Glow
        if project.deskLampEnabled && project.deskLampIntensity > 0.01 {
            let flicker = 1.0 - project.deskLampFlicker * 0.14 * (0.5 + 0.5 * sin(time * 7.3) * cos(time * 3.1))
            let strength = project.deskLampIntensity * flicker
            let warmG = 0.88 - project.deskLampWarmth * 0.18
            let warmB = 0.68 - project.deskLampWarmth * 0.42

            ctx.saveGState()
            ctx.setBlendMode(.screen)

            // Halo along lamp light bar
            let barCenter = CGPoint(x: 0.589 * size.width, y: 0.324 * size.height)
            let colors = [
                CGColor(red: 1.0, green: warmG, blue: warmB, alpha: 0.42 * strength),
                CGColor(red: 1.0, green: warmG * 0.88, blue: warmB * 0.6, alpha: 0.14 * strength),
                CGColor(red: 1.0, green: 0.7, blue: 0.3, alpha: 0.0)
            ] as CFArray
            if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 0.42, 1.0]) {
                ctx.drawRadialGradient(
                    grad,
                    startCenter: barCenter, startRadius: 4,
                    endCenter: CGPoint(x: 0.595 * size.width, y: 0.56 * size.height),
                    endRadius: size.width * 0.29,
                    options: []
                )
            }
            ctx.restoreGState()
        }

        // Bunny Nightlight Breathing Pulse
        if project.bunnyLampEnabled && project.bunnyLampPulse > 0.01 {
            let pulse = 0.55 + 0.45 * sin(time * 2.1 * project.bunnyLampSpeed)
            let alpha = (0.14 + 0.24 * pulse) * project.bunnyLampPulse
            let center = CGPoint(x: 0.564 * size.width, y: 0.538 * size.height)
            let colors = [
                CGColor(red: 1.0, green: 0.90, blue: 0.52, alpha: alpha),
                CGColor(red: 1.0, green: 0.74, blue: 0.28, alpha: alpha * 0.35),
                CGColor(red: 1.0, green: 0.65, blue: 0.2, alpha: 0.0)
            ] as CFArray
            ctx.saveGState()
            ctx.setBlendMode(.screen)
            if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 0.45, 1]) {
                ctx.drawRadialGradient(
                    grad,
                    startCenter: center, startRadius: 2,
                    endCenter: center, endRadius: size.width * 0.085,
                    options: []
                )
            }
            ctx.restoreGState()
        }

        // Subtle blue room spill during lightning flash
        if lightning > 0.02 {
            ctx.saveGState()
            ctx.setBlendMode(.screen)
            let spillCenter = CGPoint(x: 0.78 * size.width, y: 0.28 * size.height)
            let colors = [
                CGColor(red: 0.62, green: 0.80, blue: 1.0, alpha: lightning * 0.22),
                CGColor(red: 0.45, green: 0.68, blue: 1.0, alpha: 0.0)
            ] as CFArray
            if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 1]) {
                ctx.drawRadialGradient(
                    grad,
                    startCenter: spillCenter, startRadius: 10,
                    endCenter: spillCenter, endRadius: size.width * 0.65,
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
        time: Double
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
                let a = (wave - 0.15) * 0.55 * project.apartmentLightsActivity
                ctx.setFillColor(CGColor(red: 1.0, green: 0.82, blue: 0.45, alpha: a))
                ctx.fill(rect.insetBy(dx: -1.5, dy: -1.5))
            } else if wave < -0.45 && idx < 6 {
                // Softly dim an apartment window as if someone turned off their light
                ctx.setBlendMode(.normal)
                let a = (-wave - 0.45) * 0.65 * project.apartmentLightsActivity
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
        time: Double
    ) {
        guard project.mugSteamDensity > 0.01 else { return }
        ctx.saveGState()
        ctx.setBlendMode(.screen)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let baseX = 0.774 * size.width
        let baseY = 0.638 * size.height
        let wispCount = Int(8 + project.mugSteamDensity * 18)

        for i in 0..<wispCount {
            let speed = (0.14 + hash(i * 13 + 5) * 0.12) * project.mugSteamSpeed
            let life = (hash(i * 17 + 9) + time * speed).truncatingRemainder(dividingBy: 1.0)
            let rise = life * 0.175 * size.height
            let sway = sin(life * 5.2 + Double(i) * 1.4 + time * 1.2) * (6.0 + life * 18.0) * (size.width / 1024.0)
            let xOff = (hash(i * 23 + 3) - 0.5) * 0.032 * size.width
            let cx = baseX + xOff + sway
            let cy = baseY - rise
            let radius = (8.0 + life * 24.0) * (size.width / 1024.0)

            let fadeIn = min(1.0, life / 0.22)
            let fadeOut = max(0.0, 1.0 - (life - 0.25) / 0.75)
            let alpha = fadeIn * fadeOut * 0.14 * project.mugSteamDensity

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
        time: Double
    ) {
        ctx.saveGState()

        // Clip inside exact laptop screen quad
        let screenPath = CGMutablePath()
        let pts = laptopScreenNorm.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
        screenPath.move(to: pts[0])
        pts.dropFirst().forEach { screenPath.addLine(to: $0) }
        screenPath.closeSubpath()
        ctx.addPath(screenPath)
        ctx.clip()

        ctx.setBlendMode(.screen)
        let scrollOffset = time * 14.0 * project.laptopScrollSpeed
        let lineCount = 16
        for i in 0..<lineCount {
            let v = (Double(i) / Double(lineCount) + (scrollOffset / 120.0)).truncatingRemainder(dividingBy: 1.0)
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
            let huePick = i % 3
            let color: CGColor = huePick == 0
                ? CGColor(red: 0.45, green: 0.78, blue: 1.0, alpha: 0.22 * project.laptopScreenGlow)
                : huePick == 1
                ? CGColor(red: 0.75, green: 0.62, blue: 1.0, alpha: 0.20 * project.laptopScreenGlow)
                : CGColor(red: 0.45, green: 0.95, blue: 0.78, alpha: 0.18 * project.laptopScreenGlow)
            ctx.setStrokeColor(color)
            ctx.setLineWidth(max(1.2, size.height * 0.0032))
            ctx.beginPath()
            ctx.move(to: p0)
            ctx.addLine(to: p1)
            ctx.strokePath()
        }

        // Blinking code cursor
        if sin(time * 5.2) > 0 {
            let cx = (pts[0].x + pts[2].x) * 0.5
            let cy = (pts[0].y + pts[2].y) * 0.52
            ctx.setFillColor(CGColor(red: 0.65, green: 0.90, blue: 1.0, alpha: 0.75 * project.laptopScreenGlow))
            ctx.fill(CGRect(x: cx, y: cy, width: max(2, size.width * 0.0025), height: max(5, size.height * 0.012)))
        }
        ctx.restoreGState()

        // Soft cool screen light reflection onto keyboard/desk
        if project.laptopScreenGlow > 0.05 {
            ctx.saveGState()
            ctx.setBlendMode(.screen)
            let center = CGPoint(x: 0.72 * size.width, y: 0.63 * size.height)
            let colors = [
                CGColor(red: 0.45, green: 0.68, blue: 1.0, alpha: 0.16 * project.laptopScreenGlow),
                CGColor(red: 0.40, green: 0.60, blue: 1.0, alpha: 0.0)
            ] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                ctx.drawRadialGradient(
                    grad,
                    startCenter: center, startRadius: 4,
                    endCenter: center, endRadius: size.width * 0.11,
                    options: []
                )
            }
            ctx.restoreGState()
        }
    }

    // MARK: - Editable Wall Poster

    private func drawCustomPoster(
        in ctx: CGContext,
        size: CGSize,
        project: SceneProject
    ) {
        let pts = posterQuadNorm.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
        ctx.saveGState()
        let path = CGMutablePath()
        path.move(to: pts[0])
        pts.dropFirst().forEach { path.addLine(to: $0) }
        path.closeSubpath()
        ctx.addPath(path)
        ctx.clip()

        // Warm off-white poster paper gradient matching room wall lighting
        let colors = [
            CGColor(red: 0.87, green: 0.82, blue: 0.86, alpha: 1.0),
            CGColor(red: 0.96, green: 0.89, blue: 0.85, alpha: 1.0)
        ] as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
            ctx.drawLinearGradient(grad, start: pts[0], end: pts[2], options: [])
        }

        // Draw custom lines using NSGraphicsContext inside the poster bounds with gentle perspective skew
        let centerX = (pts[0].x + pts[1].x) * 0.5
        let topY = (pts[0].y + pts[1].y) * 0.5
        let posterH = (pts[3].y - pts[0].y)
        let fontSize = max(10, posterH * 0.135)

        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsCtx

        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let font = NSFont(name: "MarkerFelt-Thin", size: fontSize) ?? NSFont.systemFont(ofSize: fontSize, weight: .medium)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor(calibratedRed: 0.17, green: 0.14, blue: 0.22, alpha: 0.92),
            .paragraphStyle: style
        ]

        let lines = [project.posterLine1, project.posterLine2, project.posterLine3, project.posterSymbol]
        let posterW = pts[1].x - pts[0].x
        for (idx, line) in lines.enumerated() {
            let y = topY + posterH * (0.14 + Double(idx) * 0.205)
            let rect = CGRect(x: centerX - posterW * 0.48, y: y, width: posterW * 0.96, height: fontSize * 1.6)
            (line as NSString).draw(in: rect, withAttributes: attrs)
        }

        NSGraphicsContext.restoreGraphicsState()
        ctx.restoreGState()
    }

    // MARK: - Floating Warm Dust Motes & Bokeh

    private func drawDustMotes(
        in ctx: CGContext,
        size: CGSize,
        project: SceneProject,
        time: Double
    ) {
        guard project.dustMotesDensity > 0.01 else { return }
        ctx.saveGState()
        ctx.setBlendMode(.screen)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let count = Int(12 + project.dustMotesDensity * 42)
        let scale = size.width / 1024.0

        for i in 0..<count {
            let bx = 0.22 + hash(i * 13 + 7) * 0.65
            let by = 0.15 + hash(i * 19 + 11) * 0.68
            let speed = 0.25 + hash(i * 23 + 3) * 0.45
            let dx = sin(time * speed + Double(i) * 1.7) * 0.025
            let dy = cos(time * speed * 0.8 + Double(i) * 2.3) * 0.022
            let cx = (bx + dx) * size.width
            let cy = (by + dy) * size.height
            let r = CGFloat(1.8 + hash(i * 29 + 1) * 4.5) * scale
            let twinkle = 0.35 + 0.65 * (0.5 + 0.5 * sin(time * (1.2 + hash(i * 7)) + Double(i)))
            let alpha = twinkle * 0.38 * project.dustMotesDensity

            let colors = [
                CGColor(red: 1.0, green: 0.91, blue: 0.68, alpha: alpha),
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

    // MARK: - Vignette, Scanlines & Film Grain

    private func drawVignetteAndFilmLook(
        in ctx: CGContext,
        size: CGSize,
        project: SceneProject,
        time: Double
    ) {
        let colorSpace = CGColorSpaceCreateDeviceRGB()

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
            ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: project.lofiScanlines * 0.35))
            let step = max(3.0, size.height / 180.0)
            var y: CGFloat = 0
            while y < size.height {
                ctx.fill(CGRect(x: 0, y: y, width: size.width, height: 1.0))
                y += step
            }
            ctx.restoreGState()
        }
    }

    // MARK: - Study Video Overlay

    private func drawStudyOverlay(
        in ctx: CGContext,
        size: CGSize,
        project: SceneProject,
        time: Double
    ) {
        let scale = size.width / 1024.0
        let pad = 22.0 * scale
        let boxW = 290.0 * scale
        let boxH = 68.0 * scale
        let rect = CGRect(x: pad, y: size.height - boxH - pad, width: boxW, height: boxH)

        ctx.saveGState()
        let path = CGPath(roundedRect: rect, cornerWidth: 14 * scale, cornerHeight: 14 * scale, transform: nil)
        ctx.addPath(path)
        ctx.setFillColor(CGColor(red: 0.08, green: 0.09, blue: 0.15, alpha: 0.68))
        ctx.fillPath()

        ctx.addPath(path)
        ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.18))
        ctx.setLineWidth(1.0 * scale)
        ctx.strokePath()

        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsCtx

        let titleFont = NSFont.systemFont(ofSize: 15 * scale, weight: .semibold)
        let subFont = NSFont.monospacedDigitSystemFont(ofSize: 12 * scale, weight: .regular)
        (project.overlayTitle as NSString).draw(
            at: CGPoint(x: rect.minX + 16 * scale, y: rect.minY + 13 * scale),
            withAttributes: [.font: titleFont, .foregroundColor: NSColor.white]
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
        (subtitleText as NSString).draw(
            at: CGPoint(x: rect.minX + 16 * scale, y: rect.minY + 37 * scale),
            withAttributes: [
                .font: subFont,
                .foregroundColor: NSColor(calibratedWhite: 0.85, alpha: 0.9)
            ]
        )

        NSGraphicsContext.restoreGraphicsState()
        ctx.restoreGState()
    }

    // MARK: - CoreImage Color Grade & Soft Bloom

    private func applyColorGrading(to image: CGImage, project: SceneProject) -> CGImage? {
        var ciImage = CIImage(cgImage: image)
        let extent = ciImage.extent

        if let colorControls = CIFilter(name: "CIColorControls") {
            colorControls.setValue(ciImage, forKey: kCIInputImageKey)
            colorControls.setValue(project.brightness, forKey: kCIInputBrightnessKey)
            colorControls.setValue(project.contrast, forKey: kCIInputContrastKey)
            colorControls.setValue(project.saturation, forKey: kCIInputSaturationKey)
            if let out = colorControls.outputImage { ciImage = out }
        }

        if abs(project.warmth) > 0.005, let temp = CIFilter(name: "CITemperatureAndTint") {
            temp.setValue(ciImage, forKey: kCIInputImageKey)
            let kelvin = 6500.0 + project.warmth * 2600.0
            temp.setValue(CIVector(x: kelvin, y: 0), forKey: "inputNeutral")
            temp.setValue(CIVector(x: 6500, y: 0), forKey: "inputTargetNeutral")
            if let out = temp.outputImage { ciImage = out }
        }

        if project.bloomStrength > 0.02, let bloom = CIFilter(name: "CIBloom") {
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
