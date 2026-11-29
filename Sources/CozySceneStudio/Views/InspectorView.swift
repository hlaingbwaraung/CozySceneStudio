import CozySceneCore
import SwiftUI

struct InspectorView: View {
    @Binding var project: SceneProject
    let selectedSection: DetailSection
    @Binding var audioEnabled: Bool
    let onResetSection: () -> Void
    let onResetAll: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    Image(systemName: selectedSection.icon)
                        .foregroundStyle(selectedSection.accentColor)
                        .font(.title3)
                    Text(selectedSection.rawValue)
                        .font(.headline)
                    Spacer()
                    Menu {
                        Button("Reset \(selectedSection.rawValue)") { onResetSection() }
                        Divider()
                        Button("Reset All Settings", role: .destructive) { onResetAll() }
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.caption)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("Reset settings")
                }
                .padding(.bottom, 2)

                Divider()

                switch selectedSection {
                case .rain:
                    rainControls
                case .lighting:
                    lightingControls
                case .steam:
                    steamControls
                case .laptop:
                    laptopControls
                case .poster:
                    posterControls
                case .city:
                    cityControls
                case .particles:
                    particlesControls
                case .camera:
                    cameraControls
                case .color:
                    colorControls
                case .overlay:
                    overlayControls
                case .audio:
                    audioControls
                }
            }
            .padding(16)
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.6))
    }

    @ViewBuilder
    private var rainControls: some View {
        Toggle("Enable Window Rain", isOn: $project.rainEnabled)
        SliderRow(title: "Rain Intensity", value: $project.rainIntensity, range: 0...1, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Fall Speed", value: $project.rainSpeed, range: 0.3...2.2, format: "%.2fx")
        SliderRow(title: "Wind Tilt", value: $project.rainWindAngle, range: -0.4...0.4, format: "%.0f°", multiplier: 57.2958)
        Divider()
        Toggle("Sliding Glass Droplets", isOn: $project.glassDropsEnabled)
        SliderRow(title: "Droplet Density", value: $project.glassDropsDensity, range: 0...1, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Window Condensation Mist", value: $project.glassMist, range: 0...1, format: "%.0f%%", multiplier: 100)
        Divider()
        Toggle("Distant Lightning Flashes", isOn: $project.lightningEnabled)
        SliderRow(title: "Storm Frequency", value: $project.lightningFrequency, range: 0...1, format: "%.0f%%", multiplier: 100)
    }

    @ViewBuilder
    private var lightingControls: some View {
        Toggle("Desk Lamp Warm Glow", isOn: $project.deskLampEnabled)
        SliderRow(title: "Lamp Brightness", value: $project.deskLampIntensity, range: 0...1, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Lamp Warmth", value: $project.deskLampWarmth, range: 0...1, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Subtle Flicker", value: $project.deskLampFlicker, range: 0...1, format: "%.0f%%", multiplier: 100)
        Divider()
        Toggle("Bunny Nightlight Pulse", isOn: $project.bunnyLampEnabled)
        SliderRow(title: "Pulse Glow Strength", value: $project.bunnyLampPulse, range: 0...1, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Pulse Speed", value: $project.bunnyLampSpeed, range: 0.3...2.5, format: "%.2fx")
    }

    @ViewBuilder
    private var steamControls: some View {
        Toggle("Rising Mug Steam", isOn: $project.mugSteamEnabled)
        SliderRow(title: "Steam Density", value: $project.mugSteamDensity, range: 0...1, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Rise Speed", value: $project.mugSteamSpeed, range: 0.4...2.0, format: "%.2fx")
        Text("Emits soft translucent vapor wisps directly from the pink bunny mug rim.")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var laptopControls: some View {
        Toggle("Animate Laptop Code", isOn: $project.laptopAnimEnabled)
        SliderRow(title: "Code Scroll Speed", value: $project.laptopScrollSpeed, range: 0...1.5, format: "%.2fx")
        SliderRow(title: "Screen Glow & Spill", value: $project.laptopScreenGlow, range: 0...1, format: "%.0f%%", multiplier: 100)
    }

    @ViewBuilder
    private var posterControls: some View {
        Toggle("Customize Wall Poster Text", isOn: $project.customPosterEnabled)
        Group {
            TextField("Line 1", text: $project.posterLine1)
            TextField("Line 2", text: $project.posterLine2)
            TextField("Line 3", text: $project.posterLine3)
            TextField("Symbol", text: $project.posterSymbol)
        }
        .textFieldStyle(.roundedBorder)
        .disabled(!project.customPosterEnabled)

        Text("Replaces the framed wall quote in matching perspective and room lighting.")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var cityControls: some View {
        Toggle("Twinkling Apartment Lights", isOn: $project.apartmentLightsEnabled)
        SliderRow(title: "Window Activity", value: $project.apartmentLightsActivity, range: 0...1, format: "%.0f%%", multiplier: 100)
        Text("Subtly turns distant apartment building windows on and off outside the rainy window.")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var particlesControls: some View {
        Toggle("Floating Warm Dust Motes", isOn: $project.dustMotesEnabled)
        SliderRow(title: "Particle Density", value: $project.dustMotesDensity, range: 0...1, format: "%.0f%%", multiplier: 100)
    }

    @ViewBuilder
    private var cameraControls: some View {
        Toggle("Enable Camera Motion", isOn: $project.cameraEnabled)
        Toggle("Seamless Loop Curve", isOn: $project.loopSeamless)
        SliderRow(title: "Breathing Zoom", value: $project.cameraZoomAmount, range: 0...0.12, format: "%.1f%%", multiplier: 100)
        SliderRow(title: "Horizontal Drift", value: $project.cameraPanX, range: -0.04...0.04, format: "%.1f%%", multiplier: 100)
        SliderRow(title: "Vertical Drift", value: $project.cameraPanY, range: -0.04...0.04, format: "%.1f%%", multiplier: 100)
    }

    @ViewBuilder
    private var colorControls: some View {
        SliderRow(title: "Brightness", value: $project.brightness, range: -0.25...0.25, format: "%+.2f")
        SliderRow(title: "Contrast", value: $project.contrast, range: 0.75...1.45, format: "%.2f")
        SliderRow(title: "Saturation", value: $project.saturation, range: 0.4...1.6, format: "%.2f")
        SliderRow(title: "Room Warmth", value: $project.warmth, range: -0.3...0.3, format: "%+.2f")
        SliderRow(title: "Night Sky Deep Blue", value: $project.nightBlueBoost, range: 0...0.5, format: "%.0f%%", multiplier: 100)
        Divider()
        SliderRow(title: "Soft Lamp Bloom", value: $project.bloomStrength, range: 0...1, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Vignette", value: $project.vignette, range: 0...0.85, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Film Grain", value: $project.filmGrain, range: 0...0.5, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Lo-Fi Scanlines", value: $project.lofiScanlines, range: 0...0.4, format: "%.0f%%", multiplier: 100)
    }

    @ViewBuilder
    private var overlayControls: some View {
        Toggle("Show Study Video Badge", isOn: $project.overlayEnabled)
        TextField("Title", text: $project.overlayTitle)
            .textFieldStyle(.roundedBorder)
        TextField("Subtitle", text: $project.overlaySubtitle)
            .textFieldStyle(.roundedBorder)
        Toggle("Countdown Study Timer", isOn: $project.showLiveTimer)
        Stepper("Timer Minutes: \(project.timerStartMinutes) min", value: $project.timerStartMinutes, in: 5...90, step: 5)
    }

    @ViewBuilder
    private var audioControls: some View {
        Toggle("Preview Live Ambience", isOn: $audioEnabled)
            .toggleStyle(.switch)
        Divider()
        SliderRow(title: "Rain on Glass", value: $project.audioRainVolume, range: 0...1, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Distant Thunder", value: $project.audioThunderVolume, range: 0...1, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Vinyl Crackle", value: $project.audioVinylVolume, range: 0...1, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Warm Lo-Fi Pad", value: $project.audioPadVolume, range: 0...1, format: "%.0f%%", multiplier: 100)
        Text("Synthesized in stereo with AVAudioEngine and interleaved directly into exported MP4/MOV videos.")
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}

struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let format: String
    var multiplier: Double = 1.0

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.subheadline)
                Spacer()
                Text(String(format: format, value * multiplier))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Slider(value: $value, in: range)
        }
    }
}
