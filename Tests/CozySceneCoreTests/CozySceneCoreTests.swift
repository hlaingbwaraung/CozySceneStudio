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

    func testLightningAndThunderAreLockedInTime() {
        var project = SceneProject()
        project.lightningEnabled = true
        project.lightningFrequency = 0.9

        // Calm before first strike at t = 2.2s
        XCTAssertEqual(SceneRenderer.lightningIntensity(at: -0.5, project: project), 0.0)
        XCTAssertEqual(SceneRenderer.lightningIntensity(at: 1.0, project: project), 0.0)
        XCTAssertEqual(SceneRenderer.thunderEnvelope(at: 2.0, project: project), 0.0)

        // Peak flash at t = 2.245s followed by rolling thunder at t = 2.52s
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
        XCTAssertEqual(project.activeSubtitle(at: 7.0)?.text, original[1].text)
    }

    func testVoiceTrackAudioSyncAndTrackMuteRespect() {
        let sampleRate = 44_100.0
        let totalFrames = Int(2.0 * sampleRate)
        var voiceSamples = [Float](repeating: 0, count: totalFrames * 2)
        // Put a clean 440 Hz tone strictly between 0.8s and 1.2s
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

        XCTAssertEqual(voiceTrack.level(at: 0.2), 0.0, accuracy: 0.01)
        XCTAssertGreaterThan(voiceTrack.level(at: 1.0), 0.5)

        var project = SceneProject()
        project.duration = 2.0
        project.audioRainVolume = 0
        project.audioThunderVolume = 0
        project.audioVinylVolume = 0
        project.audioPadVolume = 0
        project.voiceEnabled = true
        project.voiceVolume = 1.0

        let mixed = AmbientAudioEngine.renderOfflineAudioBuffer(
            project: project,
            voiceTrack: voiceTrack,
            sampleRate: sampleRate
        )
        // Silent at t = 0.2s, audible at t = 1.0s
        let quietFrame = Int(0.2 * sampleRate) * 2
        let loudSlice = mixed[(Int(0.95 * sampleRate) * 2)..<(Int(1.05 * sampleRate) * 2)]
        let peakLoud = loudSlice.map { abs($0) }.max() ?? 0
        XCTAssertEqual(abs(mixed[quietFrame]), 0.0, accuracy: 0.001)
        XCTAssertGreaterThan(peakLoud, 0.45)

        // Muting the voice timeline track silences voice in exact lockstep
        project.trackRanges["voice"] = TrackRange(start: 0.0, end: 1.0, muted: true)
        let mutedMixed = AmbientAudioEngine.renderOfflineAudioBuffer(
            project: project,
            voiceTrack: voiceTrack,
            sampleRate: sampleRate
        )
        let mutedPeak = mutedMixed.map { abs($0) }.max() ?? 0
        XCTAssertEqual(mutedPeak, 0.0, accuracy: 0.001)
    }

    func testRendererProducesFramesWithSubtitlesPosterAndAllEffects() throws {
        let base = try XCTUnwrap(CozySceneResources.loadDefaultSceneImage())
        let renderer = SceneRenderer()
        var project = SceneProject()
        project.customPosterEnabled = true
        project.posterLine1 = "Focus Now"
        project.posterLine2 = "Build Great"
        project.posterLine3 = "macOS Apps"
        project.overlayEnabled = true
        project.subtitlesEnabled = true
        project.subtitleHighlightWord = true
        project.filmGrain = 0.25
        project.lofiScanlines = 0.15
        project.bloomStrength = 0.5

        let frame = try XCTUnwrap(renderer.renderFrame(
            baseImage: base,
            project: project,
            time: 2.25,
            size: CGSize(width: 640, height: 360),
            voiceLevel: 0.72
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

    func testVideoExporterProducesSyncedMP4WithVoiceSubtitlesAndAudio() async throws {
        let base = try XCTUnwrap(CozySceneResources.loadDefaultSceneImage())
        var project = SceneProject()
        project.duration = 1.5
        project.fps = 24
        project.width = 640
        project.height = 360
        project.overlayEnabled = true
        project.subtitlesEnabled = true
        project.customPosterEnabled = true

        let voiceSamples = [Float](repeating: 0.05, count: Int(1.5 * 44_100) * 2)
        let voiceTrack = VoiceAudioTrack(
            samples: voiceSamples,
            sampleRate: 44_100,
            sourceDescription: "Test Sync Voice",
            isCustomFile: false
        )

        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("CozySceneSyncedTest_\(UUID().uuidString).mp4")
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
        XCTAssertEqual(videoTracks.count, 1, "Exported MP4 must contain 1 video track")
        XCTAssertEqual(audioTracks.count, 1, "Exported MP4 must contain 1 stereo AAC audio track")

        let duration = try await asset.load(.duration)
        XCTAssertGreaterThan(CMTimeGetSeconds(duration), 1.35)
    }
}
