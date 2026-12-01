import AVFoundation
import CoreGraphics
import XCTest
@testable import CozySceneCore

final class CozySceneCoreTests: XCTestCase {
    private func rgbaBytes(of image: CGImage) -> [UInt8] {
        let w = image.width
        let h = image.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        bytes.withUnsafeMutableBytes { raw in
            guard let ptr = raw.baseAddress,
                  let ctx = CGContext(
                      data: ptr,
                      width: w,
                      height: h,
                      bitsPerComponent: 8,
                      bytesPerRow: w * 4,
                      space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return }
            // Flip so row 0 in memory corresponds to top of image (y = 0)
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return bytes
    }

    /// Reads RGB triple at top-left normalized coordinate (nx, ny) where y=0 is TOP of image.
    private func rgbAt(bytes: [UInt8], width: Int, height: Int, nx: Double, ny: Double) -> (Int, Int, Int) {
        let x = min(width - 1, max(0, Int((nx * Double(width)).rounded())))
        // CGContext data buffer has row 0 at TOP of image on macOS
        let y = min(height - 1, max(0, Int((ny * Double(height)).rounded())))
        let i = (y * width + x) * 4
        return (Int(bytes[i]), Int(bytes[i + 1]), Int(bytes[i + 2]))
    }

    private func pixelDiff(_ a: (Int, Int, Int), _ b: (Int, Int, Int)) -> Int {
        abs(a.0 - b.0) + abs(a.1 - b.1) + abs(a.2 - b.2)
    }

    func testDefaultSceneImageAndAllFifteenMasksLoad() throws {
        let image = try XCTUnwrap(CozySceneResources.loadDefaultSceneImage(), "Bundled scene artwork should load")
        XCTAssertEqual(image.width, 1024)
        XCTAssertEqual(image.height, 576)

        let windowMask = try XCTUnwrap(CozySceneResources.loadAlphaMask(named: "mask_window_glass"), "Window glass mask must load")
        XCTAssertEqual(windowMask.width, 1024)
        XCTAssertEqual(windowMask.height, 576)

        XCTAssertEqual(RoomItemKind.allCases.count, 14)
        for kind in RoomItemKind.allCases {
            let mask = try XCTUnwrap(CozySceneResources.loadAlphaMask(named: kind.maskFileName), "Mask \(kind.maskFileName) must load")
            XCTAssertEqual(mask.width, 1024)
            XCTAssertEqual(mask.height, 576)
        }
    }

    func testRainNeverLeaksIntoRoomPixels() throws {
        let base = try XCTUnwrap(CozySceneResources.loadDefaultSceneImage())
        let renderer = SceneRenderer()
        let size = CGSize(width: 512, height: 288)

        // Isolate ONLY rain/mist/lightning — disable every other effect & grading
        var baseProj = SceneProject()
        baseProj.cameraEnabled = false
        baseProj.deskLampEnabled = false
        baseProj.bunnyLampEnabled = false
        baseProj.apartmentLightsEnabled = false
        baseProj.mugSteamEnabled = false
        baseProj.laptopAnimEnabled = false
        baseProj.dustMotesEnabled = false
        baseProj.subtitlesEnabled = false
        baseProj.overlayEnabled = false
        baseProj.brightness = 0
        baseProj.contrast = 1.0
        baseProj.saturation = 1.0
        baseProj.warmth = 0
        baseProj.vignette = 0
        baseProj.filmGrain = 0
        baseProj.bloomStrength = 0
        baseProj.lofiScanlines = 0
        baseProj.rainEnabled = false
        baseProj.lightningEnabled = false

        var rainProj = baseProj
        rainProj.rainEnabled = true
        rainProj.rainIntensity = 1.0
        rainProj.glassDropsDensity = 1.0
        rainProj.glassMist = 0.65
        rainProj.nightBlueBoost = 0.35
        rainProj.lightningEnabled = true
        rainProj.lightningFrequency = 0.9

        // Render right at a peak lightning flash (t = 2.245s) for maximum rain/flash contrast
        let cleanFrame = try XCTUnwrap(renderer.renderFrame(baseImage: base, project: baseProj, time: 2.245, size: size))
        let rainFrame = try XCTUnwrap(renderer.renderFrame(baseImage: base, project: rainProj, time: 2.245, size: size))

        let cleanBytes = rgbaBytes(of: cleanFrame)
        let rainBytes = rgbaBytes(of: rainFrame)
        let w = cleanFrame.width
        let h = cleanFrame.height

        // 1. Pixels strictly OUTSIDE the window glass MUST show rain/lightning
        let skyLeftDiff = pixelDiff(
            rgbAt(bytes: cleanBytes, width: w, height: h, nx: 0.64, ny: 0.14),
            rgbAt(bytes: rainBytes, width: w, height: h, nx: 0.64, ny: 0.14)
        )
        let skyRightDiff = pixelDiff(
            rgbAt(bytes: cleanBytes, width: w, height: h, nx: 0.82, ny: 0.14),
            rgbAt(bytes: rainBytes, width: w, height: h, nx: 0.82, ny: 0.14)
        )
        XCTAssertGreaterThan(skyLeftDiff, 20, "Left window glass should show rain & lightning")
        XCTAssertGreaterThan(skyRightDiff, 20, "Right window glass should show rain & lightning")

        // 2. Pixels INSIDE the room (including foreground objects overlapping window!) MUST have ZERO rain!
        rainProj.lightningEnabled = false
        let rainOnlyFrame = try XCTUnwrap(renderer.renderFrame(baseImage: base, project: rainProj, time: 2.245, size: size))
        let rainOnlyBytes = rgbaBytes(of: rainOnlyFrame)

        let roomCheckpoints: [(String, Double, Double)] = [
            ("Bottom-right desk (proves mask is upright)", 0.82, 0.85),
            ("Girl sweater", 0.42, 0.65),
            ("Bed comforter", 0.12, 0.70),
            ("Potted plant leaf", 0.66, 0.44),
            ("Colored pencils in cup", 0.62, 0.53),
            ("Laptop screen", 0.73, 0.58),
            ("Bunny nightlight", 0.564, 0.53),
            ("Right curtain", 0.97, 0.25)
        ]

        for (label, nx, ny) in roomCheckpoints {
            let d = pixelDiff(
                rgbAt(bytes: cleanBytes, width: w, height: h, nx: nx, ny: ny),
                rgbAt(bytes: rainOnlyBytes, width: w, height: h, nx: nx, ny: ny)
            )
            XCTAssertEqual(d, 0, "Rain leaked into room at \(label) (\(nx), \(ny)) with diff=\(d)")
        }
    }

    func testPerItemColorAndTextEditingAppliesStrictlyInsideMasks() throws {
        let base = try XCTUnwrap(CozySceneResources.loadDefaultSceneImage())
        let renderer = SceneRenderer()
        let size = CGSize(width: 512, height: 288)

        var baseProj = SceneProject()
        baseProj.cameraEnabled = false
        baseProj.rainEnabled = false
        baseProj.lightningEnabled = false
        baseProj.deskLampEnabled = false
        baseProj.bunnyLampEnabled = false
        baseProj.apartmentLightsEnabled = false
        baseProj.mugSteamEnabled = false
        baseProj.laptopAnimEnabled = false
        baseProj.dustMotesEnabled = false
        baseProj.subtitlesEnabled = false
        baseProj.overlayEnabled = false
        baseProj.brightness = 0
        baseProj.contrast = 1.0
        baseProj.saturation = 1.0
        baseProj.warmth = 0
        baseProj.vignette = 0
        baseProj.filmGrain = 0
        baseProj.bloomStrength = 0

        var editedProj = baseProj
        editedProj.sweaterEdit = ItemColorEdit(enabled: true, color: SceneColor(hex: 0x22C55E), strength: 0.9)
        editedProj.mugEdit = ItemColorEdit(enabled: true, color: SceneColor(hex: 0x06B6D4), strength: 0.9)
        editedProj.beddingEdit = ItemColorEdit(enabled: true, color: SceneColor(hex: 0xFB7185), strength: 0.9)
        editedProj.mugCustomTextEnabled = true
        editedProj.mugText = "LOFI"
        editedProj.laptopCustomTextEnabled = true
        editedProj.laptopCustomText = "let cozy = true"
        editedProj.customPosterEnabled = true
        editedProj.posterBgColor = SceneColor(hex: 0x1E293B)
        editedProj.posterTextColor = SceneColor(hex: 0xFDE047)

        let clean = rgbaBytes(of: try XCTUnwrap(renderer.renderFrame(baseImage: base, project: baseProj, time: 1.0, size: size)))
        let edited = rgbaBytes(of: try XCTUnwrap(renderer.renderFrame(baseImage: base, project: editedProj, time: 1.0, size: size)))
        let w = Int(size.width), h = Int(size.height)

        // Sweater pixel changed significantly
        XCTAssertGreaterThan(pixelDiff(rgbAt(bytes: clean, width: w, height: h, nx: 0.42, ny: 0.65),
                                       rgbAt(bytes: edited, width: w, height: h, nx: 0.42, ny: 0.65)), 25)
        // Mug pixel changed significantly
        XCTAssertGreaterThan(pixelDiff(rgbAt(bytes: clean, width: w, height: h, nx: 0.752, ny: 0.69),
                                       rgbAt(bytes: edited, width: w, height: h, nx: 0.752, ny: 0.69)), 25)
        // Bed comforter purple check changed significantly
        XCTAssertGreaterThan(pixelDiff(rgbAt(bytes: clean, width: w, height: h, nx: 0.12, ny: 0.70),
                                       rgbAt(bytes: edited, width: w, height: h, nx: 0.12, ny: 0.70)), 25)
        // Untouched sky pixel outside edited items stays identical
        XCTAssertEqual(pixelDiff(rgbAt(bytes: clean, width: w, height: h, nx: 0.82, ny: 0.14),
                                 rgbAt(bytes: edited, width: w, height: h, nx: 0.82, ny: 0.14)), 0)
    }

    func testLightningAndThunderAreLockedInTime() {
        var project = SceneProject()
        project.lightningEnabled = true
        project.lightningFrequency = 0.9

        XCTAssertEqual(SceneRenderer.lightningIntensity(at: -0.5, project: project), 0.0)
        XCTAssertEqual(SceneRenderer.lightningIntensity(at: 1.0, project: project), 0.0)
        XCTAssertEqual(SceneRenderer.thunderEnvelope(at: 2.0, project: project), 0.0)
        XCTAssertGreaterThan(SceneRenderer.lightningIntensity(at: 2.245, project: project), 0.8)
        XCTAssertGreaterThan(SceneRenderer.thunderEnvelope(at: 2.52, project: project), 0.7)
    }

    func testSubtitleSRTRoundTripAndActiveCueMatching() {
        let original = SubtitleCue.defaultCozyCues
        let srt = SubtitleSRT.format(original)
        let parsed = SubtitleSRT.parse(srt)
        XCTAssertEqual(parsed.count, original.count)
        for (a, b) in zip(original, parsed) {
            XCTAssertEqual(a.startTime, b.startTime, accuracy: 0.01)
            XCTAssertEqual(a.endTime, b.endTime, accuracy: 0.01)
            XCTAssertEqual(a.text, b.text)
        }

        let project = SceneProject()
        XCTAssertNil(project.activeSubtitle(at: 0.1))
        XCTAssertEqual(project.activeSubtitle(at: 2.0)?.text, original[0].text)
    }

    func testVoiceTrackAudioSyncAndTrackMuteRespect() {
        let sampleRate = 44_100.0
        let totalFrames = Int(2.0 * sampleRate)
        var voiceSamples = [Float](repeating: 0, count: totalFrames * 2)
        let toneStart = Int(0.8 * sampleRate)
        let toneEnd = Int(1.2 * sampleRate)
        for f in toneStart..<toneEnd {
            let s = sin(Float(f) * 2.0 * .pi * 440.0 / Float(sampleRate)) * 0.6
            voiceSamples[f * 2] = s
            voiceSamples[f * 2 + 1] = s
        }
        let voiceTrack = VoiceAudioTrack(
            samples: voiceSamples,
            sampleRate: sampleRate,
            sourceDescription: "Test Tone",
            isCustomFile: false
        )

        var project = SceneProject()
        project.duration = 2.0
        project.audioRainVolume = 0
        project.audioThunderVolume = 0
        project.audioVinylVolume = 0
        project.audioPadVolume = 0
        project.voiceEnabled = true
        project.voiceVolume = 1.0

        let mixed = AmbientAudioEngine.renderOfflineAudioBuffer(project: project, voiceTrack: voiceTrack, sampleRate: sampleRate)
        let quietFrame = Int(0.2 * sampleRate) * 2
        let loudPeak = mixed[(Int(0.95 * sampleRate) * 2)..<(Int(1.05 * sampleRate) * 2)].map { abs($0) }.max() ?? 0
        XCTAssertEqual(abs(mixed[quietFrame]), 0.0, accuracy: 0.001)
        XCTAssertGreaterThan(loudPeak, 0.45)

        project.trackRanges["voice"] = TrackRange(start: 0.0, end: 1.0, muted: true)
        let mutedMixed = AmbientAudioEngine.renderOfflineAudioBuffer(project: project, voiceTrack: voiceTrack, sampleRate: sampleRate)
        XCTAssertEqual(mutedMixed.map { abs($0) }.max() ?? 0, 0.0, accuracy: 0.001)
    }

    func testVideoExporterProducesSyncedMP4WithItemEditsAndVoice() async throws {
        let base = try XCTUnwrap(CozySceneResources.loadDefaultSceneImage())
        var project = SceneProject()
        project.duration = 3.0
        project.fps = 24
        project.width = 640
        project.height = 360
        project.overlayEnabled = true
        project.subtitlesEnabled = true
        project.customPosterEnabled = true
        project.sweaterEdit = ItemColorEdit(enabled: true, color: SceneColor(hex: 0x86EFAC), strength: 0.78)
        project.mugEdit = ItemColorEdit(enabled: true, color: SceneColor(hex: 0x38BDF8), strength: 0.85)
        project.mugCustomTextEnabled = true
        project.laptopCustomTextEnabled = true

        let voiceSamples = [Float](repeating: 0.05, count: Int(3.0 * 44_100) * 2)
        let voiceTrack = VoiceAudioTrack(
            samples: voiceSamples,
            sampleRate: 44_100,
            sourceDescription: "Test Sync Voice",
            isCustomFile: false
        )

        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("CozySceneV130Test_\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: outURL) }

        let exporter = VideoExporter()
        try await exporter.export(
            baseImage: base,
            project: project,
            voiceTrack: voiceTrack,
            format: .mp4H264,
            includeAudio: true,
            outputURL: outURL
        ) { _ in }

        XCTAssertTrue(FileManager.default.fileExists(atPath: outURL.path))
        let asset = AVURLAsset(url: outURL)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(videoTracks.count, 1)
        XCTAssertEqual(audioTracks.count, 1)

        let duration = try await asset.load(.duration)
        XCTAssertGreaterThan(CMTimeGetSeconds(duration), 2.8)
    }

    func testAppUpdaterVersionParsingAndComparison() {
        let sampleScript = """
            <key>CFBundleShortVersionString</key>
            <string>1.3.2</string>
            <key>CFBundleVersion</key>
            <string>7</string>
        """
        XCTAssertEqual(AppUpdateHelper.parseVersion(fromInstallScript: sampleScript), "v1.3.2")
        XCTAssertTrue(AppUpdateHelper.isNewerVersion("v1.3.2", than: "v1.3.1"))
        XCTAssertTrue(AppUpdateHelper.isNewerVersion("v1.10.0", than: "v1.3.9"))
        XCTAssertFalse(AppUpdateHelper.isNewerVersion("v1.3.2", than: "v1.3.2"))
        XCTAssertFalse(AppUpdateHelper.isNewerVersion("v1.2.9", than: "v1.3.2"))
    }

    func testMagicPickBrushAndCustomObjectEditing() throws {
        let base = try XCTUnwrap(CozySceneResources.loadDefaultSceneImage())
        let renderer = SceneRenderer()
        let size = CGSize(width: 512, height: 288)

        // 1. Magic Pick any pixel on the Teddy Bear (0.165, 0.53)
        let magic = try XCTUnwrap(
            MagicSelectionEngine.createMagicMaskPNG(
                from: base,
                seedNormalized: CGPoint(x: 0.165, y: 0.53),
                tolerance: 0.24
            ),
            "Magic Pick should generate a valid PNG mask for any clicked object"
        )
        XCTAssertGreaterThan(magic.coverage, 0.002)
        XCTAssertLessThan(magic.coverage, 0.35)

        // 2. Brush paint expands mask; erase shrinks mask
        let painted = try XCTUnwrap(
            MagicSelectionEngine.paintStrokeOnMask(
                existingPNG: magic.pngData,
                from: CGPoint(x: 0.20, y: 0.50),
                to: CGPoint(x: 0.24, y: 0.50),
                brushRadiusNorm: 0.03,
                erase: false
            )
        )
        XCTAssertGreaterThan(painted.coverage, magic.coverage)

        let erased = try XCTUnwrap(
            MagicSelectionEngine.paintStrokeOnMask(
                existingPNG: painted.pngData,
                from: CGPoint(x: 0.20, y: 0.50),
                to: CGPoint(x: 0.24, y: 0.50),
                brushRadiusNorm: 0.04,
                erase: true
            )
        )
        XCTAssertLessThan(erased.coverage, painted.coverage)

        // 3. Render CustomObjectLayer with Color + Glow + Float Motion + Custom Text
        var baseProj = SceneProject()
        baseProj.cameraEnabled = false
        baseProj.rainEnabled = false
        baseProj.lightningEnabled = false
        baseProj.deskLampEnabled = false
        baseProj.bunnyLampEnabled = false
        baseProj.apartmentLightsEnabled = false
        baseProj.mugSteamEnabled = false
        baseProj.laptopAnimEnabled = false
        baseProj.dustMotesEnabled = false
        baseProj.subtitlesEnabled = false
        baseProj.overlayEnabled = false
        baseProj.brightness = 0
        baseProj.contrast = 1.0
        baseProj.saturation = 1.0
        baseProj.warmth = 0
        baseProj.vignette = 0
        baseProj.filmGrain = 0
        baseProj.bloomStrength = 0

        var customEdit = ObjectEditSettings(colorEnabled: true, color: SceneColor(hex: 0x38BDF8), colorStrength: 0.85)
        customEdit.glowEnabled = true
        customEdit.glowColor = SceneColor(hex: 0x38BDF8)
        customEdit.glowIntensity = 0.8
        customEdit.animationStyle = .float
        customEdit.textEnabled = true
        customEdit.text = "TEDDY"

        var editedProj = baseProj
        editedProj.customObjects = [
            CustomObjectLayer(
                name: "Picked Teddy",
                hotspot: magic.centroid,
                maskPNGData: magic.pngData,
                seedPoint: CGPoint(x: 0.165, y: 0.53),
                magicTolerance: 0.24,
                isSaturated: true,
                edit: customEdit
            )
        ]

        let clean = rgbaBytes(of: try XCTUnwrap(renderer.renderFrame(baseImage: base, project: baseProj, time: 1.0, size: size)))
        let edited = rgbaBytes(of: try XCTUnwrap(renderer.renderFrame(baseImage: base, project: editedProj, time: 1.0, size: size)))
        let w = Int(size.width), h = Int(size.height)

        // Picked teddy region changed significantly
        XCTAssertGreaterThan(pixelDiff(rgbAt(bytes: clean, width: w, height: h, nx: 0.165, ny: 0.53),
                                       rgbAt(bytes: edited, width: w, height: h, nx: 0.165, ny: 0.53)), 25)
        // Far away untouched sky pixel stays identical
        XCTAssertEqual(pixelDiff(rgbAt(bytes: clean, width: w, height: h, nx: 0.84, ny: 0.14),
                                 rgbAt(bytes: edited, width: w, height: h, nx: 0.84, ny: 0.14)), 0)
    }

    func testFullObjectEditToneGlowMotionAndTextOnNewRoomItems() throws {
        let base = try XCTUnwrap(CozySceneResources.loadDefaultSceneImage())
        let renderer = SceneRenderer()
        let size = CGSize(width: 512, height: 288)

        var baseProj = SceneProject()
        baseProj.cameraEnabled = false
        baseProj.rainEnabled = false
        baseProj.lightningEnabled = false
        baseProj.deskLampEnabled = false
        baseProj.bunnyLampEnabled = false
        baseProj.apartmentLightsEnabled = false
        baseProj.mugSteamEnabled = false
        baseProj.laptopAnimEnabled = false
        baseProj.dustMotesEnabled = false
        baseProj.subtitlesEnabled = false
        baseProj.overlayEnabled = false
        baseProj.brightness = 0
        baseProj.contrast = 1.0
        baseProj.saturation = 1.0
        baseProj.warmth = 0
        baseProj.vignette = 0
        baseProj.filmGrain = 0
        baseProj.bloomStrength = 0

        var editedProj = baseProj
        // Recolor & brighten Girl's Hair + add Hue/Glow on Potted Plant + add Text on Open Notebook
        var hairEdit = ObjectEditSettings(colorEnabled: true, color: SceneColor(hex: 0xF472B6), colorStrength: 0.88)
        hairEdit.brightness = 0.18
        hairEdit.saturation = 1.4
        editedProj.setObjectEdit(hairEdit, for: .hair)

        var plantEdit = ObjectEditSettings(colorEnabled: true, color: SceneColor(hex: 0x38BDF8), colorStrength: 0.82)
        plantEdit.hueShift = 90
        plantEdit.glowEnabled = true
        plantEdit.glowColor = SceneColor(hex: 0x38BDF8)
        editedProj.setObjectEdit(plantEdit, for: .plant)

        var nbEdit = ObjectEditSettings(colorEnabled: true, color: SceneColor(hex: 0xFEF08A), colorStrength: 0.72)
        nbEdit.textEnabled = true
        nbEdit.text = "Notes"
        editedProj.setObjectEdit(nbEdit, for: .notebook)

        let clean = rgbaBytes(of: try XCTUnwrap(renderer.renderFrame(baseImage: base, project: baseProj, time: 1.5, size: size)))
        let edited = rgbaBytes(of: try XCTUnwrap(renderer.renderFrame(baseImage: base, project: editedProj, time: 1.5, size: size)))
        let w = Int(size.width), h = Int(size.height)

        // Hair pixel changed significantly
        XCTAssertGreaterThan(pixelDiff(rgbAt(bytes: clean, width: w, height: h, nx: 0.45, ny: 0.28),
                                       rgbAt(bytes: edited, width: w, height: h, nx: 0.45, ny: 0.28)), 25)
        // Potted plant leaf changed significantly
        XCTAssertGreaterThan(pixelDiff(rgbAt(bytes: clean, width: w, height: h, nx: 0.675, ny: 0.44),
                                       rgbAt(bytes: edited, width: w, height: h, nx: 0.675, ny: 0.44)), 25)
        // Open notebook changed significantly
        XCTAssertGreaterThan(pixelDiff(rgbAt(bytes: clean, width: w, height: h, nx: 0.63, ny: 0.74),
                                       rgbAt(bytes: edited, width: w, height: h, nx: 0.63, ny: 0.74)), 25)
        // Untouched bed corner stays identical
        XCTAssertEqual(pixelDiff(rgbAt(bytes: clean, width: w, height: h, nx: 0.08, ny: 0.75),
                                 rgbAt(bytes: edited, width: w, height: h, nx: 0.08, ny: 0.75)), 0)
    }
}
