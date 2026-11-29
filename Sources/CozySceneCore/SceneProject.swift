import CoreGraphics
import Foundation
import ImageIO
import SwiftUI

/// Helper for locating and decoding bundled scene artwork reliably in both
/// SwiftPM builds (`swift run` / `swift test`) and packaged `.app` bundles.
public enum CozySceneResources {
    public static var appVersion: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return "v\(short ?? "1.2.1")"
    }

    public static var defaultSceneImageURL: URL? {
        if let mainURL = Bundle.main.url(forResource: "Cozy_Rainy_Night_Study_Room", withExtension: "png") {
            return mainURL
        }
        return Bundle.module.url(forResource: "Cozy_Rainy_Night_Study_Room", withExtension: "png")
    }

    public static func loadCGImage(from url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    public static func loadDefaultSceneImage() -> CGImage? {
        guard let url = defaultSceneImageURL else { return nil }
        return loadCGImage(from: url)
    }
}

/// A single timed subtitle / voice cue locked to the master video timeline.
public struct SubtitleCue: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var startTime: Double
    public var endTime: Double
    public var text: String

    public init(id: UUID = UUID(), startTime: Double, endTime: Double, text: String) {
        self.id = id
        self.startTime = max(0, startTime)
        self.endTime = max(startTime + 0.2, endTime)
        self.text = text
    }

    public var duration: Double { max(0.2, endTime - startTime) }

    public static var defaultCozyCues: [SubtitleCue] {
        [
            SubtitleCue(
                startTime: 0.5,
                endTime: 4.8,
                text: "Rain taps softly against the window as the city lights glow in the night."
            ),
            SubtitleCue(
                startTime: 5.3,
                endTime: 9.6,
                text: "Under the warm desk lamp, every quiet page brings a dream closer."
            ),
            SubtitleCue(
                startTime: 10.1,
                endTime: 14.7,
                text: "Steam rises gently from the pink mug while code scrolls softly on screen."
            ),
            SubtitleCue(
                startTime: 15.2,
                endTime: 19.4,
                text: "Dream big, study hard, and achieve more on this cozy rainy night."
            )
        ]
    }
}

/// Represents every editable scene detail tailored to Cozy_Rainy_Night_Study_Room.png
/// with tightly synchronized Voice, Scene, and Subtitle tracks.
public struct SceneProject: Codable, Equatable, Sendable {
    public var name: String = "Cozy Rainy Night Study"
    public var duration: Double = 20.0
    public var fps: Int = 30
    public var width: Int = 1920
    public var height: Int = 1080
    public var loopSeamless: Bool = true

    // MARK: - Window Rain & Storm
    public var rainEnabled: Bool = true
    public var rainIntensity: Double = 0.72       // 0...1
    public var rainSpeed: Double = 1.0            // 0.3...2.2
    public var rainWindAngle: Double = -0.14      // radians tilt
    public var glassDropsEnabled: Bool = true
    public var glassDropsDensity: Double = 0.65   // 0...1
    public var glassMist: Double = 0.18           // 0...1 condensation
    public var lightningEnabled: Bool = true
    public var lightningFrequency: Double = 0.28  // 0...1

    // MARK: - Room Lighting & Glows
    public var deskLampEnabled: Bool = true
    public var deskLampIntensity: Double = 0.72   // 0...1
    public var deskLampWarmth: Double = 0.75      // 0...1 (cool white -> warm amber)
    public var deskLampFlicker: Double = 0.14     // 0...1 subtle organic breathing

    public var bunnyLampEnabled: Bool = true
    public var bunnyLampPulse: Double = 0.68      // 0...1
    public var bunnyLampSpeed: Double = 1.0       // 0.3...2.5

    public var apartmentLightsEnabled: Bool = true
    public var apartmentLightsActivity: Double = 0.65 // 0...1

    // MARK: - Cozy Object Details
    public var mugSteamEnabled: Bool = true
    public var mugSteamDensity: Double = 0.76     // 0...1
    public var mugSteamSpeed: Double = 1.0        // 0.4...2.0

    public var laptopAnimEnabled: Bool = true
    public var laptopScrollSpeed: Double = 0.68   // 0...1.5
    public var laptopScreenGlow: Double = 0.60    // 0...1

    public var dustMotesEnabled: Bool = true
    public var dustMotesDensity: Double = 0.58    // 0...1

    // MARK: - Wall Poster Text Editor
    public var customPosterEnabled: Bool = false
    public var posterLine1: String = "Dream Big"
    public var posterLine2: String = "Study Hard"
    public var posterLine3: String = "Achieve More"
    public var posterSymbol: String = "♡"

    // MARK: - Synced Subtitles & Voice Narration
    public var subtitlesEnabled: Bool = true
    public var subtitleFontSize: Double = 24.0    // 16...40 (at 1024px baseline)
    public var subtitleYPosition: Double = 0.89   // 0.72...0.95
    public var subtitleBgOpacity: Double = 0.72   // 0...1
    public var subtitleHighlightWord: Bool = true
    public var subtitles: [SubtitleCue] = SubtitleCue.defaultCozyCues

    public var voiceEnabled: Bool = true
    public var voiceName: String = ""             // "" = system default macOS voice
    public var voiceRate: Double = 165.0          // 110...230 WPM
    public var voiceVolume: Double = 0.92         // 0...1
    public var customAudioOffset: Double = 0.0    // -5.0...5.0 seconds fine sync trim
    public var audioDucking: Double = 0.48        // 0...0.85 auto-duck ambience during voice

    // MARK: - Camera & Motion
    public var cameraEnabled: Bool = true
    public var cameraZoomAmount: Double = 0.035   // 0...0.12
    public var cameraPanX: Double = 0.012         // -0.05...0.05
    public var cameraPanY: Double = 0.008         // -0.05...0.05

    // MARK: - Color Grading & Film Look
    public var brightness: Double = 0.0           // -0.3...0.3
    public var contrast: Double = 1.05            // 0.7...1.5
    public var saturation: Double = 1.08          // 0.4...1.6
    public var warmth: Double = 0.08              // -0.3...0.3
    public var nightBlueBoost: Double = 0.16      // 0...0.5
    public var vignette: Double = 0.32            // 0...0.85
    public var filmGrain: Double = 0.14           // 0...0.5
    public var bloomStrength: Double = 0.36       // 0...1.0
    public var lofiScanlines: Double = 0.0        // 0...0.4

    // MARK: - Study Video Overlay
    public var overlayEnabled: Bool = false
    public var overlayTitle: String = "Late Night Study Session"
    public var overlaySubtitle: String = "Cozy Rainy Ambience"
    public var showLiveTimer: Bool = true
    public var timerStartMinutes: Int = 25

    // MARK: - Audio Ambience Mix
    public var audioRainVolume: Double = 0.62     // 0...1
    public var audioThunderVolume: Double = 0.35  // 0...1
    public var audioVinylVolume: Double = 0.20    // 0...1
    public var audioPadVolume: Double = 0.22      // 0...1

    // MARK: - Timeline Track Active Ranges (normalized 0...1 of project duration)
    public var trackRanges: [String: TrackRange] = [
        "voice": TrackRange(start: 0.0, end: 1.0, muted: false),
        "subtitles": TrackRange(start: 0.0, end: 1.0, muted: false),
        "rain": TrackRange(start: 0.0, end: 1.0, muted: false),
        "lighting": TrackRange(start: 0.0, end: 1.0, muted: false),
        "steam": TrackRange(start: 0.0, end: 1.0, muted: false),
        "laptop": TrackRange(start: 0.0, end: 1.0, muted: false),
        "particles": TrackRange(start: 0.0, end: 1.0, muted: false),
        "camera": TrackRange(start: 0.0, end: 1.0, muted: false),
        "overlay": TrackRange(start: 0.04, end: 0.96, muted: false)
    ]

    public init() {}

    /// Returns a smooth [0, 1] fade envelope for a track at normalized clip time `u`.
    public func trackEnvelope(_ id: String, normalizedTime u: Double) -> Double {
        guard let range = trackRanges[id] else { return 1.0 }
        guard !range.muted, u >= range.start, u <= range.end else { return 0.0 }
        let fadeWindow = min(0.03, (range.end - range.start) * 0.25)
        var alpha = 1.0
        if range.start > 0.001 && fadeWindow > 0 {
            alpha = min(alpha, (u - range.start) / fadeWindow)
        }
        if range.end < 0.999 && fadeWindow > 0 {
            alpha = min(alpha, (range.end - u) / fadeWindow)
        }
        return max(0.0, min(1.0, alpha))
    }

    public func isTrackActive(_ id: String, normalizedTime u: Double) -> Bool {
        trackEnvelope(id, normalizedTime: u) > 0.001
    }

    /// Returns the currently active subtitle cue at master timeline timestamp `time` (seconds).
    public func activeSubtitle(at time: Double) -> SubtitleCue? {
        guard subtitlesEnabled else { return nil }
        return subtitles.first { time >= $0.startTime && time <= $0.endTime }
    }

    /// Resets only the properties belonging to a single inspector section.
    public mutating func resetSection(_ section: DetailSection) {
        let def = SceneProject()
        switch section {
        case .subtitles:
            subtitlesEnabled = def.subtitlesEnabled
            subtitleFontSize = def.subtitleFontSize
            subtitleYPosition = def.subtitleYPosition
            subtitleBgOpacity = def.subtitleBgOpacity
            subtitleHighlightWord = def.subtitleHighlightWord
            subtitles = SubtitleCue.defaultCozyCues
            voiceEnabled = def.voiceEnabled
            voiceName = def.voiceName
            voiceRate = def.voiceRate
            voiceVolume = def.voiceVolume
            customAudioOffset = def.customAudioOffset
            audioDucking = def.audioDucking
        case .rain:
            rainEnabled = def.rainEnabled
            rainIntensity = def.rainIntensity
            rainSpeed = def.rainSpeed
            rainWindAngle = def.rainWindAngle
            glassDropsEnabled = def.glassDropsEnabled
            glassDropsDensity = def.glassDropsDensity
            glassMist = def.glassMist
            lightningEnabled = def.lightningEnabled
            lightningFrequency = def.lightningFrequency
        case .lighting:
            deskLampEnabled = def.deskLampEnabled
            deskLampIntensity = def.deskLampIntensity
            deskLampWarmth = def.deskLampWarmth
            deskLampFlicker = def.deskLampFlicker
            bunnyLampEnabled = def.bunnyLampEnabled
            bunnyLampPulse = def.bunnyLampPulse
            bunnyLampSpeed = def.bunnyLampSpeed
        case .steam:
            mugSteamEnabled = def.mugSteamEnabled
            mugSteamDensity = def.mugSteamDensity
            mugSteamSpeed = def.mugSteamSpeed
        case .laptop:
            laptopAnimEnabled = def.laptopAnimEnabled
            laptopScrollSpeed = def.laptopScrollSpeed
            laptopScreenGlow = def.laptopScreenGlow
        case .poster:
            customPosterEnabled = def.customPosterEnabled
            posterLine1 = def.posterLine1
            posterLine2 = def.posterLine2
            posterLine3 = def.posterLine3
            posterSymbol = def.posterSymbol
        case .city:
            apartmentLightsEnabled = def.apartmentLightsEnabled
            apartmentLightsActivity = def.apartmentLightsActivity
        case .particles:
            dustMotesEnabled = def.dustMotesEnabled
            dustMotesDensity = def.dustMotesDensity
        case .camera:
            cameraEnabled = def.cameraEnabled
            loopSeamless = def.loopSeamless
            cameraZoomAmount = def.cameraZoomAmount
            cameraPanX = def.cameraPanX
            cameraPanY = def.cameraPanY
        case .color:
            brightness = def.brightness
            contrast = def.contrast
            saturation = def.saturation
            warmth = def.warmth
            nightBlueBoost = def.nightBlueBoost
            vignette = def.vignette
            filmGrain = def.filmGrain
            bloomStrength = def.bloomStrength
            lofiScanlines = def.lofiScanlines
        case .overlay:
            overlayEnabled = def.overlayEnabled
            overlayTitle = def.overlayTitle
            overlaySubtitle = def.overlaySubtitle
            showLiveTimer = def.showLiveTimer
            timerStartMinutes = def.timerStartMinutes
        case .audio:
            audioRainVolume = def.audioRainVolume
            audioThunderVolume = def.audioThunderVolume
            audioVinylVolume = def.audioVinylVolume
            audioPadVolume = def.audioPadVolume
            audioDucking = def.audioDucking
        }
    }
}

public struct TrackRange: Codable, Equatable, Sendable {
    public var start: Double
    public var end: Double
    public var muted: Bool

    public init(start: Double, end: Double, muted: Bool) {
        self.start = start
        self.end = end
        self.muted = muted
    }
}

public enum DetailSection: String, CaseIterable, Identifiable, Sendable {
    case subtitles = "Voice & Subs"
    case rain = "Window Rain"
    case lighting = "Lamps & Glow"
    case steam = "Mug Steam"
    case laptop = "Laptop Screen"
    case poster = "Wall Poster"
    case city = "City Windows"
    case particles = "Dust & Bokeh"
    case camera = "Camera Motion"
    case color = "Color & Film"
    case overlay = "Study Overlay"
    case audio = "Audio Mix"

    public var id: String { rawValue }

    public var icon: String {
        switch self {
        case .subtitles: return "captions.bubble.fill"
        case .rain: return "cloud.rain.fill"
        case .lighting: return "lamp.desk.fill"
        case .steam: return "cup.and.saucer.fill"
        case .laptop: return "laptopcomputer"
        case .poster: return "text.quote"
        case .city: return "building.2.fill"
        case .particles: return "sparkles"
        case .camera: return "video.fill"
        case .color: return "paintpalette.fill"
        case .overlay: return "timer"
        case .audio: return "waveform"
        }
    }

    public var accentColor: Color {
        switch self {
        case .subtitles: return .yellow
        case .rain: return .cyan
        case .lighting: return .orange
        case .steam: return .pink
        case .laptop: return .indigo
        case .poster: return .purple
        case .city: return .mint
        case .particles: return .teal
        case .camera: return .blue
        case .color: return .pink
        case .overlay: return .green
        case .audio: return .red
        }
    }

    /// Optional normalized hotspot coordinate calibrated to Cozy_Rainy_Night_Study_Room.png
    public var hotspot: CGPoint? {
        switch self {
        case .rain: return CGPoint(x: 0.65, y: 0.16)
        case .lighting: return CGPoint(x: 0.59, y: 0.32)
        case .steam: return CGPoint(x: 0.774, y: 0.61)
        case .laptop: return CGPoint(x: 0.73, y: 0.58)
        case .poster: return CGPoint(x: 0.225, y: 0.21)
        case .city: return CGPoint(x: 0.835, y: 0.285)
        case .particles: return CGPoint(x: 0.564, y: 0.538)
        default: return nil
        }
    }
}

public enum ScenePreset: String, CaseIterable, Identifiable, Sendable {
    case cozyRainyNight = "Cozy Rainy Night"
    case midnightLofi = "Midnight Deep Lofi"
    case amberStudy = "Amber Study Glow"
    case lavenderDream = "Lavender Dream"
    case stormyThunder = "Stormy Thunder"

    public var id: String { rawValue }

    public func apply(to project: inout SceneProject) {
        switch self {
        case .cozyRainyNight:
            project.rainIntensity = 0.72
            project.rainSpeed = 1.0
            project.glassDropsDensity = 0.65
            project.lightningEnabled = true
            project.lightningFrequency = 0.28
            project.deskLampIntensity = 0.72
            project.deskLampWarmth = 0.75
            project.bunnyLampPulse = 0.68
            project.mugSteamDensity = 0.76
            project.brightness = 0.0
            project.contrast = 1.05
            project.saturation = 1.08
            project.warmth = 0.08
            project.nightBlueBoost = 0.16
            project.vignette = 0.32
            project.filmGrain = 0.14
            project.bloomStrength = 0.36
            project.lofiScanlines = 0.0
        case .midnightLofi:
            project.rainIntensity = 0.58
            project.rainSpeed = 0.85
            project.glassDropsDensity = 0.80
            project.lightningEnabled = false
            project.deskLampIntensity = 0.90
            project.deskLampWarmth = 0.86
            project.bunnyLampPulse = 0.82
            project.mugSteamDensity = 0.85
            project.brightness = -0.09
            project.contrast = 1.18
            project.saturation = 1.15
            project.warmth = 0.02
            project.nightBlueBoost = 0.32
            project.vignette = 0.52
            project.filmGrain = 0.24
            project.bloomStrength = 0.52
            project.lofiScanlines = 0.14
        case .amberStudy:
            project.rainIntensity = 0.42
            project.rainSpeed = 0.78
            project.glassDropsDensity = 0.50
            project.lightningEnabled = false
            project.deskLampIntensity = 0.96
            project.deskLampWarmth = 0.96
            project.bunnyLampPulse = 0.76
            project.mugSteamDensity = 0.92
            project.brightness = 0.04
            project.contrast = 1.08
            project.saturation = 1.16
            project.warmth = 0.24
            project.nightBlueBoost = 0.05
            project.vignette = 0.28
            project.filmGrain = 0.12
            project.bloomStrength = 0.58
            project.lofiScanlines = 0.0
        case .lavenderDream:
            project.rainIntensity = 0.50
            project.rainSpeed = 0.72
            project.glassDropsDensity = 0.62
            project.lightningEnabled = false
            project.deskLampIntensity = 0.62
            project.deskLampWarmth = 0.52
            project.bunnyLampPulse = 0.72
            project.mugSteamDensity = 0.68
            project.brightness = 0.05
            project.contrast = 0.96
            project.saturation = 1.24
            project.warmth = -0.10
            project.nightBlueBoost = 0.24
            project.vignette = 0.24
            project.filmGrain = 0.10
            project.bloomStrength = 0.60
            project.lofiScanlines = 0.06
        case .stormyThunder:
            project.rainIntensity = 1.0
            project.rainSpeed = 1.65
            project.glassDropsDensity = 0.96
            project.lightningEnabled = true
            project.lightningFrequency = 0.82
            project.deskLampIntensity = 0.78
            project.deskLampWarmth = 0.70
            project.bunnyLampPulse = 0.55
            project.mugSteamDensity = 0.60
            project.brightness = -0.08
            project.contrast = 1.16
            project.saturation = 0.96
            project.warmth = -0.06
            project.nightBlueBoost = 0.36
            project.vignette = 0.48
            project.filmGrain = 0.20
            project.bloomStrength = 0.40
            project.lofiScanlines = 0.0
        }
    }
}
