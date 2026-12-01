import AppKit
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI

/// Helper for locating and decoding bundled scene artwork and pixel-exact item masks
/// reliably in SwiftPM (`swift run` / `swift test`) and packaged `.app` bundles.
public enum CozySceneResources {
    public static var appVersion: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return "v\(short ?? "1.4.0")"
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

    /// Loads a bundled grayscale mask PNG and normalizes it into an 8-bit `DeviceGray` (no-alpha) `CGImage`,
    /// the exact format required by CoreGraphics `CGContext.clip(to:mask:)` where white (255) allows
    /// drawing, black (0) clips completely out, and intermediate grays provide smooth anti-aliased edges.
    public static func loadAlphaMask(named name: String) -> CGImage? {
        let candidates: [URL?] = [
            Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Masks"),
            Bundle.main.url(forResource: name, withExtension: "png"),
            Bundle.module.url(forResource: name, withExtension: "png", subdirectory: "Masks"),
            Bundle.module.url(forResource: name, withExtension: "png")
        ]
        var sourceCG: CGImage?
        for case let url? in candidates {
            if let img = loadCGImage(from: url) {
                sourceCG = img
                break
            }
        }
        guard let img = sourceCG else { return nil }
        return convertToDeviceGrayMask(img)
    }

    private static func convertToDeviceGrayMask(_ image: CGImage) -> CGImage? {
        let w = image.width
        let h = image.height
        guard w > 0, h > 0 else { return nil }

        let graySpace = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w,
            space: graySpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }

        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }
}

/// Codable & Sendable RGB color used across all editable scene items, text, lights, and overlays.
public struct SceneColor: Codable, Equatable, Sendable {
    public var r: Double
    public var g: Double
    public var b: Double

    public init(r: Double, g: Double, b: Double) {
        self.r = max(0, min(1, r))
        self.g = max(0, min(1, g))
        self.b = max(0, min(1, b))
    }

    public init(hex: UInt32) {
        self.r = Double((hex >> 16) & 0xFF) / 255.0
        self.g = Double((hex >> 8) & 0xFF) / 255.0
        self.b = Double(hex & 0xFF) / 255.0
    }

    public func cgColor(alpha: Double = 1.0) -> CGColor {
        CGColor(red: r, green: g, blue: b, alpha: max(0, min(1, alpha)))
    }

    public var swiftUIColor: Color {
        Color(red: r, green: g, blue: b)
    }

    public init(swiftUIColor: Color) {
        let ns = NSColor(swiftUIColor).usingColorSpace(.sRGB) ?? NSColor.white
        self.r = Double(ns.redComponent)
        self.g = Double(ns.greenComponent)
        self.b = Double(ns.blueComponent)
    }

    public var hexString: String {
        String(format: "#%02X%02X%02X", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }
}

/// Color customization settings for any recolorable item in the study room.
public struct ItemColorEdit: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var color: SceneColor
    public var strength: Double // 0...1

    public init(enabled: Bool = false, color: SceneColor, strength: Double = 0.78) {
        self.enabled = enabled
        self.color = color
        self.strength = max(0, min(1, strength))
    }
}

/// Identifies each built-in pixel-masked room object (all 14 visible items in the study room).
public enum RoomItemKind: String, CaseIterable, Identifiable, Sendable {
    case bedding = "Bed & Pillow"
    case teddy = "Teddy Bear"
    case sweater = "Girl's Sweater"
    case hair = "Girl's Hair"
    case chair = "Study Chair"
    case curtains = "Curtains"
    case wall = "Wall Paint"
    case bookshelf = "Bookshelf"
    case desk = "Desk Wood"
    case notebook = "Notebook"
    case laptopBody = "Laptop Shell"
    case plant = "Potted Plant"
    case pencils = "Pencil Cup"
    case mug = "Pink Mug"

    public var id: String { rawValue }

    public var maskFileName: String {
        switch self {
        case .bedding: return "mask_bedding"
        case .teddy: return "mask_teddy"
        case .sweater: return "mask_sweater"
        case .hair: return "mask_hair"
        case .chair: return "mask_chair"
        case .curtains: return "mask_curtains"
        case .wall: return "mask_wall"
        case .bookshelf: return "mask_bookshelf"
        case .desk: return "mask_desk"
        case .notebook: return "mask_notebook"
        case .laptopBody: return "mask_laptop_body"
        case .plant: return "mask_plant"
        case .pencils: return "mask_pencils"
        case .mug: return "mask_mug"
        }
    }

    public var defaultTintColor: SceneColor {
        switch self {
        case .bedding: return SceneColor(hex: 0xF472B6)
        case .teddy: return SceneColor(hex: 0xFDE68A)
        case .sweater: return SceneColor(hex: 0x86EFAC)
        case .hair: return SceneColor(hex: 0xF472B6)
        case .chair: return SceneColor(hex: 0x93C5FD)
        case .curtains: return SceneColor(hex: 0xC4B5FD)
        case .wall: return SceneColor(hex: 0xFED7AA)
        case .bookshelf: return SceneColor(hex: 0xFBBF24)
        case .desk: return SceneColor(hex: 0xB45309)
        case .notebook: return SceneColor(hex: 0xBAE6FD)
        case .laptopBody: return SceneColor(hex: 0xA78BFA)
        case .plant: return SceneColor(hex: 0x34D399)
        case .pencils: return SceneColor(hex: 0xFB7185)
        case .mug: return SceneColor(hex: 0x38BDF8)
        }
    }

    public var isSaturated: Bool {
        switch self {
        case .bedding, .teddy, .mug, .plant, .hair, .pencils:
            return true
        case .sweater, .chair, .curtains, .wall, .bookshelf, .desk, .notebook, .laptopBody:
            return false
        }
    }

    public var icon: String {
        switch self {
        case .bedding: return "bed.double.fill"
        case .teddy: return "teddybear.fill"
        case .sweater: return "tshirt.fill"
        case .hair: return "sparkles.rectangle.stack.fill"
        case .chair: return "chair.lounge.fill"
        case .curtains: return "curtains.open"
        case .wall: return "paintbrush.fill"
        case .bookshelf: return "books.vertical.fill"
        case .desk: return "table.furniture.fill"
        case .notebook: return "book.pages.fill"
        case .laptopBody: return "laptopcomputer"
        case .plant: return "leaf.fill"
        case .pencils: return "pencil.and.outline"
        case .mug: return "cup.and.saucer.fill"
        }
    }

    public var hotspot: CGPoint {
        switch self {
        case .bedding: return CGPoint(x: 0.11, y: 0.70)
        case .teddy: return CGPoint(x: 0.165, y: 0.53)
        case .sweater: return CGPoint(x: 0.42, y: 0.65)
        case .hair: return CGPoint(x: 0.43, y: 0.31)
        case .chair: return CGPoint(x: 0.30, y: 0.72)
        case .curtains: return CGPoint(x: 0.96, y: 0.24)
        case .wall: return CGPoint(x: 0.09, y: 0.26)
        case .bookshelf: return CGPoint(x: 0.35, y: 0.19)
        case .desk: return CGPoint(x: 0.86, y: 0.80)
        case .notebook: return CGPoint(x: 0.63, y: 0.74)
        case .laptopBody: return CGPoint(x: 0.67, y: 0.68)
        case .plant: return CGPoint(x: 0.675, y: 0.44)
        case .pencils: return CGPoint(x: 0.622, y: 0.57)
        case .mug: return CGPoint(x: 0.78, y: 0.69)
        }
    }

    /// Back-to-front draw order so foreground objects always layer naturally over background items.
    public static var renderOrder: [RoomItemKind] {
        [
            .wall, .bookshelf, .curtains, .bedding, .teddy,
            .plant, .pencils, .desk, .notebook, .laptopBody,
            .chair, .sweater, .hair, .mug
        ]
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
/// with per-item Color & Text editing, pixel-exact Window Rain masking, and locked Voice/Subtitles.
public struct SceneProject: Codable, Equatable, Sendable {
    public var name: String = "Cozy Rainy Night Study"
    public var duration: Double = 20.0
    public var fps: Int = 30
    public var width: Int = 1920
    public var height: Int = 1080
    public var loopSeamless: Bool = true

    // MARK: - Per-Item Room Color Editors (Legacy shortcuts kept 100% synced with full ObjectEditSettings)
    public var beddingEdit: ItemColorEdit = ItemColorEdit(enabled: false, color: SceneColor(hex: 0xF472B6), strength: 0.80)
    public var teddyEdit: ItemColorEdit = ItemColorEdit(enabled: false, color: SceneColor(hex: 0xFDE68A), strength: 0.72)
    public var sweaterEdit: ItemColorEdit = ItemColorEdit(enabled: false, color: SceneColor(hex: 0x86EFAC), strength: 0.76)
    public var chairEdit: ItemColorEdit = ItemColorEdit(enabled: false, color: SceneColor(hex: 0x93C5FD), strength: 0.72)
    public var curtainsEdit: ItemColorEdit = ItemColorEdit(enabled: false, color: SceneColor(hex: 0xC4B5FD), strength: 0.75)
    public var wallEdit: ItemColorEdit = ItemColorEdit(enabled: false, color: SceneColor(hex: 0xFED7AA), strength: 0.68)
    public var deskEdit: ItemColorEdit = ItemColorEdit(enabled: false, color: SceneColor(hex: 0xB45309), strength: 0.65)
    public var mugEdit: ItemColorEdit = ItemColorEdit(enabled: false, color: SceneColor(hex: 0x38BDF8), strength: 0.85)

    // MARK: - Universal "Edit Everything on Any Object" Engine (All 14 Room Objects + Unlimited Custom Picked/Brushed Objects)
    public var roomObjectEdits: [String: ObjectEditSettings] = [:]
    public var roomObjectCustomMasks: [String: Data] = [:]
    public var customObjects: [CustomObjectLayer] = []

    // MARK: - Window Rain & Storm (Masked Strictly Outside Window Glass!)
    public var rainEnabled: Bool = true
    public var rainIntensity: Double = 0.72
    public var rainSpeed: Double = 1.0
    public var rainWindAngle: Double = -0.14
    public var rainColor: SceneColor = SceneColor(hex: 0xC2E4FF)
    public var skyTintColor: SceneColor = SceneColor(hex: 0x103082)
    public var glassDropsEnabled: Bool = true
    public var glassDropsDensity: Double = 0.65
    public var glassMist: Double = 0.18
    public var lightningEnabled: Bool = true
    public var lightningFrequency: Double = 0.28

    // MARK: - Room Lighting & Glows (Custom Lamp Colors!)
    public var deskLampEnabled: Bool = true
    public var deskLampIntensity: Double = 0.72
    public var deskLampWarmth: Double = 0.75
    public var deskLampCustomColorEnabled: Bool = false
    public var deskLampColor: SceneColor = SceneColor(hex: 0xFFCC78)
    public var deskLampFlicker: Double = 0.14

    public var bunnyLampEnabled: Bool = true
    public var bunnyLampPulse: Double = 0.68
    public var bunnyLampSpeed: Double = 1.0
    public var bunnyLampColor: SceneColor = SceneColor(hex: 0xFFE885)

    public var apartmentLightsEnabled: Bool = true
    public var apartmentLightsActivity: Double = 0.65
    public var apartmentLightsColor: SceneColor = SceneColor(hex: 0xFFD475)

    // MARK: - Mug Steam & Custom Mug Text
    public var mugSteamEnabled: Bool = true
    public var mugSteamDensity: Double = 0.76
    public var mugSteamSpeed: Double = 1.0
    public var mugSteamColor: SceneColor = SceneColor(hex: 0xFFF5F0)
    public var mugCustomTextEnabled: Bool = false
    public var mugText: String = "COZY"
    public var mugTextColor: SceneColor = SceneColor(hex: 0xFFFFFF)

    // MARK: - Laptop Screen (Custom Code Text + Colors!)
    public var laptopAnimEnabled: Bool = true
    public var laptopScrollSpeed: Double = 0.68
    public var laptopScreenGlow: Double = 0.60
    public var laptopCodeColor: SceneColor = SceneColor(hex: 0x73C7FF)
    public var laptopCustomTextEnabled: Bool = false
    public var laptopBgColor: SceneColor = SceneColor(hex: 0x161E34)
    public var laptopCustomText: String = "import CozyScene\n// Late Night Focus\nlet mood = \"Rainy\"\nstudy(hours: 2)\nachieveDreams()"

    // MARK: - Dust & Bokeh
    public var dustMotesEnabled: Bool = true
    public var dustMotesDensity: Double = 0.58
    public var dustMotesColor: SceneColor = SceneColor(hex: 0xFFEBB2)

    // MARK: - Wall Poster Text & Color Editor
    public var customPosterEnabled: Bool = false
    public var posterLine1: String = "Dream Big"
    public var posterLine2: String = "Study Hard"
    public var posterLine3: String = "Achieve More"
    public var posterSymbol: String = "♡"
    public var posterBgColor: SceneColor = SceneColor(hex: 0xEFE0DE)
    public var posterTextColor: SceneColor = SceneColor(hex: 0x2B2438)

    // MARK: - Synced Subtitles & Voice Narration
    public var subtitlesEnabled: Bool = true
    public var subtitleFontSize: Double = 24.0
    public var subtitleYPosition: Double = 0.89
    public var subtitleBgOpacity: Double = 0.72
    public var subtitleHighlightWord: Bool = true
    public var subtitleTextColor: SceneColor = SceneColor(hex: 0xFFFFFF)
    public var subtitleHighlightColor: SceneColor = SceneColor(hex: 0xFDE047)
    public var subtitleBgColor: SceneColor = SceneColor(hex: 0x0A0C18)
    public var subtitles: [SubtitleCue] = SubtitleCue.defaultCozyCues

    public var voiceEnabled: Bool = true
    public var voiceName: String = ""
    public var voiceRate: Double = 165.0
    public var voiceVolume: Double = 0.92
    public var customAudioOffset: Double = 0.0
    public var audioDucking: Double = 0.48

    // MARK: - Camera & Motion
    public var cameraEnabled: Bool = true
    public var cameraZoomAmount: Double = 0.035
    public var cameraPanX: Double = 0.012
    public var cameraPanY: Double = 0.008

    // MARK: - Color Grading & Film Look
    public var brightness: Double = 0.0
    public var contrast: Double = 1.05
    public var saturation: Double = 1.08
    public var warmth: Double = 0.08
    public var nightBlueBoost: Double = 0.16
    public var vignette: Double = 0.32
    public var filmGrain: Double = 0.14
    public var bloomStrength: Double = 0.36
    public var lofiScanlines: Double = 0.0

    // MARK: - Study Video Overlay
    public var overlayEnabled: Bool = false
    public var overlayTitle: String = "Late Night Study Session"
    public var overlaySubtitle: String = "Cozy Rainy Ambience"
    public var overlayAccentColor: SceneColor = SceneColor(hex: 0x38BDF8)
    public var overlayTextColor: SceneColor = SceneColor(hex: 0xFFFFFF)
    public var showLiveTimer: Bool = true
    public var timerStartMinutes: Int = 25

    // MARK: - Audio Ambience Mix
    public var audioRainVolume: Double = 0.62
    public var audioThunderVolume: Double = 0.35
    public var audioVinylVolume: Double = 0.20
    public var audioPadVolume: Double = 0.22

    // MARK: - Timeline Track Active Ranges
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

    public func itemEdit(for kind: RoomItemKind) -> ItemColorEdit {
        if let full = roomObjectEdits[kind.rawValue] {
            return ItemColorEdit(enabled: full.colorEnabled, color: full.color, strength: full.colorStrength)
        }
        switch kind {
        case .bedding: return beddingEdit
        case .teddy: return teddyEdit
        case .sweater: return sweaterEdit
        case .chair: return chairEdit
        case .curtains: return curtainsEdit
        case .wall: return wallEdit
        case .desk: return deskEdit
        case .mug: return mugEdit
        default:
            return ItemColorEdit(enabled: false, color: kind.defaultTintColor, strength: 0.78)
        }
    }

    public mutating func setItemEdit(_ edit: ItemColorEdit, for kind: RoomItemKind) {
        switch kind {
        case .bedding: beddingEdit = edit
        case .teddy: teddyEdit = edit
        case .sweater: sweaterEdit = edit
        case .chair: chairEdit = edit
        case .curtains: curtainsEdit = edit
        case .wall: wallEdit = edit
        case .desk: deskEdit = edit
        case .mug: mugEdit = edit
        default: break
        }
        var full = objectEdit(for: kind)
        full.colorEnabled = edit.enabled
        full.color = edit.color
        full.colorStrength = edit.strength
        roomObjectEdits[kind.rawValue] = full
    }

    /// Returns the complete edit settings (Color, Hue/Sat/Bright/Contrast, Glow, Blur, Opacity,
    /// Move/Scale/Rotate, Live Animation, Custom Text & Sticker) for any of the 14 room objects.
    public func objectEdit(for kind: RoomItemKind) -> ObjectEditSettings {
        if let stored = roomObjectEdits[kind.rawValue] {
            return stored
        }
        let legacy: ItemColorEdit
        switch kind {
        case .bedding: legacy = beddingEdit
        case .teddy: legacy = teddyEdit
        case .sweater: legacy = sweaterEdit
        case .chair: legacy = chairEdit
        case .curtains: legacy = curtainsEdit
        case .wall: legacy = wallEdit
        case .desk: legacy = deskEdit
        case .mug: legacy = mugEdit
        default:
            legacy = ItemColorEdit(enabled: false, color: kind.defaultTintColor, strength: 0.78)
        }
        return ObjectEditSettings(
            colorEnabled: legacy.enabled,
            color: legacy.color,
            colorStrength: legacy.strength
        )
    }

    public mutating func setObjectEdit(_ edit: ObjectEditSettings, for kind: RoomItemKind) {
        roomObjectEdits[kind.rawValue] = edit
        let legacy = ItemColorEdit(enabled: edit.colorEnabled, color: edit.color, strength: edit.colorStrength)
        switch kind {
        case .bedding: beddingEdit = legacy
        case .teddy: teddyEdit = legacy
        case .sweater: sweaterEdit = legacy
        case .chair: chairEdit = legacy
        case .curtains: curtainsEdit = legacy
        case .wall: wallEdit = legacy
        case .desk: deskEdit = legacy
        case .mug: mugEdit = legacy
        default: break
        }
    }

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

    public func activeSubtitle(at time: Double) -> SubtitleCue? {
        guard subtitlesEnabled else { return nil }
        return subtitles.first { time >= $0.startTime && time <= $0.endTime }
    }

    public mutating func resetSection(_ section: DetailSection) {
        let def = SceneProject()
        switch section {
        case .roomItems:
            beddingEdit = def.beddingEdit
            teddyEdit = def.teddyEdit
            sweaterEdit = def.sweaterEdit
            chairEdit = def.chairEdit
            curtainsEdit = def.curtainsEdit
            wallEdit = def.wallEdit
            deskEdit = def.deskEdit
            mugEdit = def.mugEdit
            roomObjectEdits = [:]
            roomObjectCustomMasks = [:]
            customObjects = []
        case .subtitles:
            subtitlesEnabled = def.subtitlesEnabled
            subtitleFontSize = def.subtitleFontSize
            subtitleYPosition = def.subtitleYPosition
            subtitleBgOpacity = def.subtitleBgOpacity
            subtitleHighlightWord = def.subtitleHighlightWord
            subtitleTextColor = def.subtitleTextColor
            subtitleHighlightColor = def.subtitleHighlightColor
            subtitleBgColor = def.subtitleBgColor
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
            rainColor = def.rainColor
            skyTintColor = def.skyTintColor
            glassDropsEnabled = def.glassDropsEnabled
            glassDropsDensity = def.glassDropsDensity
            glassMist = def.glassMist
            lightningEnabled = def.lightningEnabled
            lightningFrequency = def.lightningFrequency
        case .lighting:
            deskLampEnabled = def.deskLampEnabled
            deskLampIntensity = def.deskLampIntensity
            deskLampWarmth = def.deskLampWarmth
            deskLampCustomColorEnabled = def.deskLampCustomColorEnabled
            deskLampColor = def.deskLampColor
            deskLampFlicker = def.deskLampFlicker
            bunnyLampEnabled = def.bunnyLampEnabled
            bunnyLampPulse = def.bunnyLampPulse
            bunnyLampSpeed = def.bunnyLampSpeed
            bunnyLampColor = def.bunnyLampColor
        case .steam:
            mugEdit = def.mugEdit
            mugSteamEnabled = def.mugSteamEnabled
            mugSteamDensity = def.mugSteamDensity
            mugSteamSpeed = def.mugSteamSpeed
            mugSteamColor = def.mugSteamColor
            mugCustomTextEnabled = def.mugCustomTextEnabled
            mugText = def.mugText
            mugTextColor = def.mugTextColor
        case .laptop:
            laptopAnimEnabled = def.laptopAnimEnabled
            laptopScrollSpeed = def.laptopScrollSpeed
            laptopScreenGlow = def.laptopScreenGlow
            laptopCodeColor = def.laptopCodeColor
            laptopCustomTextEnabled = def.laptopCustomTextEnabled
            laptopBgColor = def.laptopBgColor
            laptopCustomText = def.laptopCustomText
        case .poster:
            customPosterEnabled = def.customPosterEnabled
            posterLine1 = def.posterLine1
            posterLine2 = def.posterLine2
            posterLine3 = def.posterLine3
            posterSymbol = def.posterSymbol
            posterBgColor = def.posterBgColor
            posterTextColor = def.posterTextColor
        case .city:
            apartmentLightsEnabled = def.apartmentLightsEnabled
            apartmentLightsActivity = def.apartmentLightsActivity
            apartmentLightsColor = def.apartmentLightsColor
        case .particles:
            dustMotesEnabled = def.dustMotesEnabled
            dustMotesDensity = def.dustMotesDensity
            dustMotesColor = def.dustMotesColor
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
            overlayAccentColor = def.overlayAccentColor
            overlayTextColor = def.overlayTextColor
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
    case roomItems = "Any Object"
    case subtitles = "Voice & Subs"
    case rain = "Window Rain"
    case lighting = "Lamps & Glow"
    case steam = "Mug & Steam"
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
        case .roomItems: return "paintpalette.fill"
        case .subtitles: return "captions.bubble.fill"
        case .rain: return "cloud.rain.fill"
        case .lighting: return "lamp.desk.fill"
        case .steam: return "cup.and.saucer.fill"
        case .laptop: return "laptopcomputer"
        case .poster: return "text.quote"
        case .city: return "building.2.fill"
        case .particles: return "sparkles"
        case .camera: return "video.fill"
        case .color: return "slider.horizontal.3"
        case .overlay: return "timer"
        case .audio: return "waveform"
        }
    }

    public var accentColor: Color {
        switch self {
        case .roomItems: return .pink
        case .subtitles: return .yellow
        case .rain: return .cyan
        case .lighting: return .orange
        case .steam: return .pink
        case .laptop: return .indigo
        case .poster: return .purple
        case .city: return .mint
        case .particles: return .teal
        case .camera: return .blue
        case .color: return .cyan
        case .overlay: return .green
        case .audio: return .red
        }
    }

    public var hotspot: CGPoint? {
        switch self {
        case .rain: return CGPoint(x: 0.65, y: 0.16)
        case .lighting: return CGPoint(x: 0.59, y: 0.32)
        case .steam: return CGPoint(x: 0.78, y: 0.68)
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
