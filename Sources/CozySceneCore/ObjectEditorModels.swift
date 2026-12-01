import CoreGraphics
import Foundation

/// Live motion / glow / color animations that can be attached to ANY room object or custom object.
public enum ObjectAnimationStyle: String, CaseIterable, Codable, Identifiable, Sendable {
    case none = "None"
    case float = "Gentle Float"
    case sway = "Soft Sway"
    case pulseGlow = "Pulse Glow"
    case bounce = "Heartbeat Bounce"
    case rainbow = "Color Cycle"

    public var id: String { rawValue }
}

/// Complete "edit everything" settings applicable to ANY built-in room item OR any custom picked/brushed object.
public struct ObjectEditSettings: Codable, Equatable, Sendable {
    // Color & Tone
    public var colorEnabled: Bool = false
    public var color: SceneColor = SceneColor(hex: 0x38BDF8)
    public var colorStrength: Double = 0.78

    public var hueShift: Double = 0.0       // -180...180 degrees
    public var saturation: Double = 1.0     // 0...2.0
    public var brightness: Double = 0.0     // -0.6...0.6
    public var contrast: Double = 1.0       // 0.5...1.8
    public var opacity: Double = 1.0        // 0...1.0 (0 hides/dims object)
    public var blurRadius: Double = 0.0     // 0...16 px

    // Object Glow / Aura
    public var glowEnabled: Bool = false
    public var glowColor: SceneColor = SceneColor(hex: 0x38BDF8)
    public var glowIntensity: Double = 0.65 // 0...1.5

    // Transform & Motion
    public var offsetX: Double = 0.0        // -0.25...0.25 normalized width
    public var offsetY: Double = 0.0        // -0.25...0.25 normalized height
    public var scale: Double = 1.0          // 0.5...1.8
    public var rotationDegrees: Double = 0.0 // -45...45 deg
    public var animationStyle: ObjectAnimationStyle = .none
    public var animationSpeed: Double = 1.0  // 0.2...3.0
    public var animationAmount: Double = 0.5 // 0...1.0

    // Custom Text Label on ANY Object
    public var textEnabled: Bool = false
    public var text: String = ""
    public var textColor: SceneColor = SceneColor(hex: 0xFFFFFF)
    public var textBgColor: SceneColor = SceneColor(hex: 0x0F172A)
    public var textBgOpacity: Double = 0.65
    public var textSize: Double = 16.0
    public var textOffsetX: Double = 0.0
    public var textOffsetY: Double = 0.0
    public var textRotation: Double = 0.0

    // Custom Image / Sticker / Logo Overlay on ANY Object
    public var stickerPNGData: Data? = nil
    public var stickerScale: Double = 0.14  // fraction of canvas width
    public var stickerOpacity: Double = 1.0
    public var stickerOffsetX: Double = 0.0
    public var stickerOffsetY: Double = 0.0
    public var stickerRotation: Double = 0.0

    public init(
        colorEnabled: Bool = false,
        color: SceneColor = SceneColor(hex: 0x38BDF8),
        colorStrength: Double = 0.78
    ) {
        self.colorEnabled = colorEnabled
        self.color = color
        self.colorStrength = max(0, min(1, colorStrength))
    }

    /// True if any visual adjustment, transform, glow, animation, text, or sticker is active.
    public var hasVisualChanges: Bool {
        colorEnabled
            || abs(hueShift) > 0.5
            || abs(saturation - 1.0) > 0.01
            || abs(brightness) > 0.01
            || abs(contrast - 1.0) > 0.01
            || opacity < 0.99
            || blurRadius > 0.1
            || glowEnabled
            || hasTransformOrMotion
            || (textEnabled && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            || stickerPNGData != nil
    }

    public var hasPixelToneChanges: Bool {
        abs(hueShift) > 0.5
            || abs(saturation - 1.0) > 0.01
            || abs(brightness) > 0.01
            || abs(contrast - 1.0) > 0.01
            || blurRadius > 0.1
            || animationStyle == .rainbow
    }

    public var hasTransformOrMotion: Bool {
        abs(offsetX) > 0.0005
            || abs(offsetY) > 0.0005
            || abs(scale - 1.0) > 0.002
            || abs(rotationDegrees) > 0.1
            || animationStyle == .float
            || animationStyle == .sway
            || animationStyle == .bounce
    }
}

/// A user-created object layer selected via Magic Pick, Brush Paint, Shape Mask, or Free Floating Text/Sticker.
/// Works on ANY object in the default study room OR ANY custom image loaded by the user.
public struct CustomObjectLayer: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var hotspotX: Double
    public var hotspotY: Double
    public var maskPNGData: Data?
    public var seedX: Double?
    public var seedY: Double?
    public var magicTolerance: Double
    public var isSaturated: Bool
    public var edit: ObjectEditSettings

    public var hotspot: CGPoint {
        get { CGPoint(x: hotspotX, y: hotspotY) }
        set { hotspotX = newValue.x; hotspotY = newValue.y }
    }

    public var seedPoint: CGPoint? {
        get {
            guard let x = seedX, let y = seedY else { return nil }
            return CGPoint(x: x, y: y)
        }
        set {
            seedX = newValue.map { Double($0.x) }
            seedY = newValue.map { Double($0.y) }
        }
    }

    public init(
        id: UUID = UUID(),
        name: String,
        hotspot: CGPoint,
        maskPNGData: Data? = nil,
        seedPoint: CGPoint? = nil,
        magicTolerance: Double = 0.18,
        isSaturated: Bool = false,
        edit: ObjectEditSettings = ObjectEditSettings()
    ) {
        self.id = id
        self.name = name
        self.hotspotX = Double(hotspot.x)
        self.hotspotY = Double(hotspot.y)
        self.maskPNGData = maskPNGData
        self.seedX = seedPoint.map { Double($0.x) }
        self.seedY = seedPoint.map { Double($0.y) }
        self.magicTolerance = magicTolerance
        self.isSaturated = isSaturated
        self.edit = edit
    }
}

/// Identifies the currently selected object in the Any Object Studio (either a built-in room object or custom object).
public enum EditableObjectTarget: Hashable, Sendable {
    case roomItem(RoomItemKind)
    case custom(UUID)
}
