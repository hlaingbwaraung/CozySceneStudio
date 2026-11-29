import Foundation
import SwiftUI

/// Represents every editable scene detail tailored to Cozy_Rainy_Night_Study_Room.png
/// as well as general cozy/lofi still-image-to-video projects.
struct SceneProject: Codable, Equatable {
    var name: String = "Cozy Rainy Night Study"
    var duration: Double = 20.0
    var fps: Int = 30
    var width: Int = 1920
    var height: Int = 1080
    var loopSeamless: Bool = true

    // MARK: - Window Rain & Storm
    var rainEnabled: Bool = true
    var rainIntensity: Double = 0.72       // 0...1
    var rainSpeed: Double = 1.0            // 0.3...2.2
    var rainWindAngle: Double = -0.14      // radians tilt
    var glassDropsEnabled: Bool = true
    var glassDropsDensity: Double = 0.65   // 0...1
    var glassMist: Double = 0.18           // 0...1 condensation
    var lightningEnabled: Bool = true
    var lightningFrequency: Double = 0.28  // 0...1

    // MARK: - Room Lighting & Glows
    var deskLampEnabled: Bool = true
    var deskLampIntensity: Double = 0.70   // 0...1
    var deskLampWarmth: Double = 0.75      // 0...1 (cool white -> warm amber)
    var deskLampFlicker: Double = 0.12     // 0...1 subtle organic breathing

    var bunnyLampEnabled: Bool = true
    var bunnyLampPulse: Double = 0.65      // 0...1
    var bunnyLampSpeed: Double = 1.0       // 0.3...2.5

    var apartmentLightsEnabled: Bool = true
    var apartmentLightsActivity: Double = 0.60 // 0...1

    // MARK: - Cozy Object Details
    var mugSteamEnabled: Bool = true
    var mugSteamDensity: Double = 0.72     // 0...1
    var mugSteamSpeed: Double = 1.0        // 0.4...2.0

    var laptopAnimEnabled: Bool = true
    var laptopScrollSpeed: Double = 0.65   // 0...1.5
    var laptopScreenGlow: Double = 0.55    // 0...1

    var dustMotesEnabled: Bool = true
    var dustMotesDensity: Double = 0.55    // 0...1

    // MARK: - Wall Poster Text Editor
    var customPosterEnabled: Bool = false
    var posterLine1: String = "Dream Big"
    var posterLine2: String = "Study Hard"
    var posterLine3: String = "Achieve More"
    var posterSymbol: String = "♡"

    // MARK: - Camera & Motion
    var cameraEnabled: Bool = true
    var cameraZoomAmount: Double = 0.035   // 0...0.12
    var cameraPanX: Double = 0.012         // -0.05...0.05
    var cameraPanY: Double = 0.008         // -0.05...0.05

    // MARK: - Color Grading & Film Look
    var brightness: Double = 0.0           // -0.3...0.3
    var contrast: Double = 1.05            // 0.7...1.5
    var saturation: Double = 1.08          // 0.4...1.6
    var warmth: Double = 0.08              // -0.3...0.3
    var nightBlueBoost: Double = 0.14      // 0...0.5
    var vignette: Double = 0.32            // 0...0.85
    var filmGrain: Double = 0.14           // 0...0.5
    var bloomStrength: Double = 0.35       // 0...1.0
    var lofiScanlines: Double = 0.0        // 0...0.4

    // MARK: - Study Video Overlay
    var overlayEnabled: Bool = false
    var overlayTitle: String = "Late Night Study Session"
    var overlaySubtitle: String = "Lo-Fi Rain Ambience • 25:00"
    var showLiveTimer: Bool = true
    var timerStartMinutes: Int = 25

    // MARK: - Audio Ambience Mix
    var audioRainVolume: Double = 0.65     // 0...1
    var audioThunderVolume: Double = 0.35  // 0...1
    var audioVinylVolume: Double = 0.22    // 0...1
    var audioPadVolume: Double = 0.25      // 0...1

    // MARK: - Timeline Track Active Ranges (normalized 0...1 of project duration)
    var trackRanges: [String: TrackRange] = [
        "rain": TrackRange(start: 0.0, end: 1.0, muted: false),
        "lighting": TrackRange(start: 0.0, end: 1.0, muted: false),
        "steam": TrackRange(start: 0.0, end: 1.0, muted: false),
        "laptop": TrackRange(start: 0.0, end: 1.0, muted: false),
        "particles": TrackRange(start: 0.0, end: 1.0, muted: false),
        "camera": TrackRange(start: 0.0, end: 1.0, muted: false),
        "overlay": TrackRange(start: 0.05, end: 0.95, muted: false)
    ]

    func isTrackActive(_ id: String, normalizedTime u: Double) -> Bool {
        guard let range = trackRanges[id] else { return true }
        return !range.muted && u >= range.start && u <= range.end
    }
}

struct TrackRange: Codable, Equatable {
    var start: Double
    var end: Double
    var muted: Bool
}

enum DetailSection: String, CaseIterable, Identifiable {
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

    var id: String { rawValue }

    var icon: String {
        switch self {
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

    var accentColor: Color {
        switch self {
        case .rain: return .cyan
        case .lighting: return .orange
        case .steam: return .pink
        case .laptop: return .indigo
        case .poster: return .purple
        case .city: return .yellow
        case .particles: return .mint
        case .camera: return .blue
        case .color: return .teal
        case .overlay: return .green
        case .audio: return .red
        }
    }

    /// Optional normalized hotspot coordinate on Cozy_Rainy_Night_Study_Room.png
    var hotspot: CGPoint? {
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

enum ScenePreset: String, CaseIterable, Identifiable {
    case cozyRainyNight = "Cozy Rainy Night"
    case midnightLofi = "Midnight Deep Lofi"
    case amberStudy = "Amber Study Glow"
    case lavenderDream = "Lavender Dream"
    case stormyThunder = "Stormy Thunder"

    var id: String { rawValue }

    func apply(to project: inout SceneProject) {
        switch self {
        case .cozyRainyNight:
            project.rainIntensity = 0.72
            project.rainSpeed = 1.0
            project.glassDropsDensity = 0.65
            project.lightningEnabled = true
            project.lightningFrequency = 0.25
            project.deskLampIntensity = 0.70
            project.deskLampWarmth = 0.75
            project.bunnyLampPulse = 0.65
            project.mugSteamDensity = 0.72
            project.brightness = 0.0
            project.contrast = 1.05
            project.saturation = 1.08
            project.warmth = 0.08
            project.nightBlueBoost = 0.14
            project.vignette = 0.32
            project.filmGrain = 0.14
            project.bloomStrength = 0.35
            project.lofiScanlines = 0.0
        case .midnightLofi:
            project.rainIntensity = 0.58
            project.rainSpeed = 0.85
            project.glassDropsDensity = 0.78
            project.lightningEnabled = false
            project.deskLampIntensity = 0.88
            project.deskLampWarmth = 0.85
            project.bunnyLampPulse = 0.80
            project.mugSteamDensity = 0.82
            project.brightness = -0.09
            project.contrast = 1.18
            project.saturation = 1.15
            project.warmth = 0.02
            project.nightBlueBoost = 0.30
            project.vignette = 0.52
            project.filmGrain = 0.24
            project.bloomStrength = 0.55
            project.lofiScanlines = 0.12
        case .amberStudy:
            project.rainIntensity = 0.42
            project.rainSpeed = 0.78
            project.glassDropsDensity = 0.50
            project.lightningEnabled = false
            project.deskLampIntensity = 0.95
            project.deskLampWarmth = 0.96
            project.bunnyLampPulse = 0.75
            project.mugSteamDensity = 0.90
            project.brightness = 0.04
            project.contrast = 1.08
            project.saturation = 1.16
            project.warmth = 0.22
            project.nightBlueBoost = 0.05
            project.vignette = 0.28
            project.filmGrain = 0.12
            project.bloomStrength = 0.60
            project.lofiScanlines = 0.0
        case .lavenderDream:
            project.rainIntensity = 0.50
            project.rainSpeed = 0.72
            project.glassDropsDensity = 0.60
            project.lightningEnabled = false
            project.deskLampIntensity = 0.62
            project.deskLampWarmth = 0.55
            project.bunnyLampPulse = 0.70
            project.mugSteamDensity = 0.65
            project.brightness = 0.05
            project.contrast = 0.96
            project.saturation = 1.22
            project.warmth = -0.08
            project.nightBlueBoost = 0.22
            project.vignette = 0.24
            project.filmGrain = 0.10
            project.bloomStrength = 0.65
            project.lofiScanlines = 0.05
        case .stormyThunder:
            project.rainIntensity = 1.0
            project.rainSpeed = 1.65
            project.glassDropsDensity = 0.95
            project.lightningEnabled = true
            project.lightningFrequency = 0.82
            project.deskLampIntensity = 0.78
            project.deskLampWarmth = 0.72
            project.bunnyLampPulse = 0.55
            project.mugSteamDensity = 0.60
            project.brightness = -0.07
            project.contrast = 1.16
            project.saturation = 0.96
            project.warmth = -0.05
            project.nightBlueBoost = 0.34
            project.vignette = 0.48
            project.filmGrain = 0.20
            project.bloomStrength = 0.40
            project.lofiScanlines = 0.0
        }
    }
}
