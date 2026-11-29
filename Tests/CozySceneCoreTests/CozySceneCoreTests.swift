import AVFoundation
import CoreGraphics
import XCTest
@testable import CozySceneCore

final class CozySceneCoreTests: XCTestCase {
    func testDefaultSceneImageLoadsAtNativeResolution() throws {
        let image = try XCTUnwrap(CozySceneResources.loadDefaultSceneImage(), "Bundled Cozy_Rainy_Night_Study_Room.png should load")
        XCTAssertEqual(image.width, 1024)
        XCTAssertEqual(image.height, 576)
    }

    func testLightningIntensityNeverTriggersAtNegativeTime() {
        var project = SceneProject()
        project.lightningEnabled = true
        project.lightningFrequency = 0.9
        XCTAssertEqual(SceneRenderer.lightningIntensity(at: -0.5, project: project), 0.0)
        XCTAssertGreaterThan(SceneRenderer.lightningIntensity(at: 0.045, project: project), 0.5)
    }

    func testRendererProducesFramesWithAllEffectsEnabled() throws {
        let base = try XCTUnwrap(CozySceneResources.loadDefaultSceneImage())
        let renderer = SceneRenderer()
        var project = SceneProject()
        project.customPosterEnabled = true
        project.posterLine1 = "Focus Now"
        project.posterLine2 = "Build Great"
        project.posterLine3 = "macOS Apps"
        project.overlayEnabled = true
        project.filmGrain = 0.25
        project.lofiScanlines = 0.15
        project.bloomStrength = 0.5

        let frame = try XCTUnwrap(renderer.renderFrame(
            baseImage: base,
            project: project,
            time: 3.5,
            size: CGSize(width: 640, height: 360)
        ))
        XCTAssertEqual(frame.width, 640)
        XCTAssertEqual(frame.height, 360)
    }

    func testTrackFadeEnvelopeAndSectionReset() {
        var project = SceneProject()
        project.trackRanges["rain"] = TrackRange(start: 0.2, end: 0.8, muted: false)
        XCTAssertEqual(project.trackEnvelope("rain", normalizedTime: 0.1), 0.0)
        XCTAssertEqual(project.trackEnvelope("rain", normalizedTime: 0.5), 1.0)
        XCTAssertEqual(project.trackEnvelope("rain", normalizedTime: 0.9), 0.0)

        project.rainIntensity = 0.12
        project.resetSection(.rain)
        XCTAssertEqual(project.rainIntensity, SceneProject().rainIntensity)
    }

    func testOfflineAudioBufferIsFiniteStereoAndFadesCleanly() {
        var project = SceneProject()
        project.duration = 1.5
        let pcm = AmbientAudioEngine.renderOfflineAudioBuffer(project: project, sampleRate: 44_100)
        XCTAssertEqual(pcm.count, Int(1.5 * 44_100) * 2)
        XCTAssertTrue(pcm.allSatisfy { $0.isFinite && abs($0) <= 1.0 })
        // Fade-in starts at 0
        XCTAssertEqual(pcm[0], 0.0, accuracy: 0.001)
    }

    func testVideoExporterProducesPlayableMP4WithVideoAndAudioTracks() async throws {
        let base = try XCTUnwrap(CozySceneResources.loadDefaultSceneImage())
        var project = SceneProject()
        project.duration = 1.0
        project.fps = 24
        project.width = 640
        project.height = 360
        project.overlayEnabled = true
        project.customPosterEnabled = true

        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("CozySceneTest_\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: outURL) }

        let exporter = VideoExporter()
        try await exporter.export(
            baseImage: base,
            project: project,
            format: .mp4H264,
            includeAudio: true,
            outputURL: outURL
        ) { _ in }

        XCTAssertTrue(FileManager.default.fileExists(atPath: outURL.path))
        let asset = AVURLAsset(url: outURL)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(videoTracks.count, 1, "Exported MP4 must contain 1 video track")
        XCTAssertEqual(audioTracks.count, 1, "Exported MP4 must contain 1 stereo AAC audio track")

        let duration = try await asset.load(.duration)
        XCTAssertGreaterThan(CMTimeGetSeconds(duration), 0.85)
    }
}
