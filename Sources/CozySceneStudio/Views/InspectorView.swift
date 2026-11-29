import CozySceneCore
import SwiftUI

struct InspectorView: View {
    @ObservedObject var controller: StudioController

    private var project: Binding<SceneProject> { $controller.project }
    private var selectedSection: DetailSection { controller.selectedSection }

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
                        Button("Reset \(selectedSection.rawValue)") { controller.resetSelectedSection() }
                        Divider()
                        Button("Reset All Settings", role: .destructive) { controller.resetAll() }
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
                case .subtitles:
                    subtitlesAndVoiceControls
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

    // MARK: - Voice & Timed Subtitles Inspector

    @ViewBuilder
    private var subtitlesAndVoiceControls: some View {
        // Voice Synchronization Card
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "waveform.badge.mic")
                    .foregroundStyle(.yellow)
                Text("Voice Narration Sync")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if controller.isSynthesizingVoice {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            Text(controller.voiceStatusText)
                .font(.caption)
                .foregroundStyle(.secondary)

            Toggle("Enable Voice Audio Track", isOn: project.voiceEnabled)

            Picker("macOS Voice", selection: project.voiceName) {
                Text("System Default").tag("")
                ForEach(controller.availableVoices, id: \.self) { name in
                    Text(name).tag(name)
                }
            }

            SliderRow(title: "Speech Rate", value: project.voiceRate, range: 110...230, format: "%.0f WPM")
            SliderRow(title: "Voice Volume", value: project.voiceVolume, range: 0...1, format: "%.0f%%", multiplier: 100)
            SliderRow(title: "Auto-Duck Rain/Music", value: project.audioDucking, range: 0...0.85, format: "%.0f%%", multiplier: 100)

            if controller.voiceTrack?.isCustomFile == true {
                SliderRow(title: "Audio Sync Offset", value: project.customAudioOffset, range: -5.0...5.0, format: "%+.2fs")
            }

            HStack(spacing: 8) {
                Button {
                    Task { await controller.synthesizeAndSyncVoice(autoAlignTiming: true) }
                } label: {
                    Label("Auto-Sync Voice", systemImage: "sparkles")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(controller.isSynthesizingVoice)

                Button {
                    controller.importCustomVoiceFile()
                } label: {
                    Label("Import Audio", systemImage: "music.note.list")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(controller.isSynthesizingVoice)
            }
        }
        .padding(10)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))

        Divider()

        // Subtitle Display Style
        Toggle("Show Synced Subtitles", isOn: project.subtitlesEnabled)
        Toggle("Highlight Active Spoken Word", isOn: project.subtitleHighlightWord)
        SliderRow(title: "Subtitle Font Size", value: project.subtitleFontSize, range: 16...40, format: "%.0f pt")
        SliderRow(title: "Vertical Position", value: project.subtitleYPosition, range: 0.72...0.95, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Backdrop Opacity", value: project.subtitleBgOpacity, range: 0...1, format: "%.0f%%", multiplier: 100)

        Divider()

        // Timed Subtitle Cue Editor
        HStack {
            Text("Subtitle Cues (\(controller.project.subtitles.count))")
                .font(.subheadline.weight(.semibold))
            Spacer()
            Button {
                controller.addSubtitleCue()
            } label: {
                Image(systemName: "plus.circle.fill")
            }
            .buttonStyle(.borderless)
            .help("Add subtitle cue")

            Menu {
                Button("Fit Subtitles Across Duration") { controller.fitSubtitlesToCurrentDuration() }
                Divider()
                Button("Import .srt Subtitles…") { controller.importSRTFile() }
                Button("Export .srt Subtitles…") { controller.exportSRTFile() }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }

        VStack(spacing: 8) {
            ForEach($controller.project.subtitles) { $cue in
                let isCurrent = controller.currentTime >= cue.startTime && controller.currentTime <= cue.endTime
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Button {
                            controller.seek(to: cue.startTime)
                        } label: {
                            Image(systemName: isCurrent ? "play.circle.fill" : "play.circle")
                                .foregroundStyle(isCurrent ? Color.yellow : Color.secondary)
                        }
                        .buttonStyle(.borderless)
                        .help("Jump playhead to this cue")

                        TextField("Start", value: $cue.startTime, format: .number.precision(.fractionLength(2)))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 52)
                            .font(.caption.monospacedDigit())

                        Text("→")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        TextField("End", value: $cue.endTime, format: .number.precision(.fractionLength(2)))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 52)
                            .font(.caption.monospacedDigit())

                        Text("s")
                            .font(.caption2)
                            .foregroundStyle(.secondary)

                        Spacer()

                        Button(role: .destructive) {
                            controller.deleteSubtitleCue(id: cue.id)
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                    }

                    TextField("Subtitle text", text: $cue.text, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(1...3)
                        .font(.caption)
                }
                .padding(8)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(isCurrent ? Color.yellow.opacity(0.14) : Color.primary.opacity(0.04))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .strokeBorder(isCurrent ? Color.yellow.opacity(0.6) : Color.clear, lineWidth: 1)
                        )
                )
            }
        }
    }

    @ViewBuilder
    private var rainControls: some View {
        Toggle("Enable Window Rain", isOn: project.rainEnabled)
        SliderRow(title: "Rain Intensity", value: project.rainIntensity, range: 0...1, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Fall Speed", value: project.rainSpeed, range: 0.3...2.2, format: "%.2fx")
        SliderRow(title: "Wind Tilt", value: project.rainWindAngle, range: -0.4...0.4, format: "%.0f°", multiplier: 57.2958)
        Divider()
        Toggle("Sliding Glass Droplets", isOn: project.glassDropsEnabled)
        SliderRow(title: "Droplet Density", value: project.glassDropsDensity, range: 0...1, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Window Condensation Mist", value: project.glassMist, range: 0...1, format: "%.0f%%", multiplier: 100)
        Divider()
        Toggle("Distant Lightning Flashes", isOn: project.lightningEnabled)
        SliderRow(title: "Storm Frequency", value: project.lightningFrequency, range: 0...1, format: "%.0f%%", multiplier: 100)
    }

    @ViewBuilder
    private var lightingControls: some View {
        Toggle("Desk Lamp Warm Glow", isOn: project.deskLampEnabled)
        SliderRow(title: "Lamp Brightness", value: project.deskLampIntensity, range: 0...1, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Lamp Warmth", value: project.deskLampWarmth, range: 0...1, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Subtle Flicker", value: project.deskLampFlicker, range: 0...1, format: "%.0f%%", multiplier: 100)
        Divider()
        Toggle("Bunny Nightlight Pulse", isOn: project.bunnyLampEnabled)
        SliderRow(title: "Pulse Glow Strength", value: project.bunnyLampPulse, range: 0...1, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Pulse Speed", value: project.bunnyLampSpeed, range: 0.3...2.5, format: "%.2fx")
    }

    @ViewBuilder
    private var steamControls: some View {
        Toggle("Rising Mug Steam", isOn: project.mugSteamEnabled)
        SliderRow(title: "Steam Density", value: project.mugSteamDensity, range: 0...1, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Rise Speed", value: project.mugSteamSpeed, range: 0.4...2.0, format: "%.2fx")
        Text("Emits soft translucent vapor wisps directly from the pink bunny mug rim.")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var laptopControls: some View {
        Toggle("Animate Laptop Code", isOn: project.laptopAnimEnabled)
        SliderRow(title: "Code Scroll Speed", value: project.laptopScrollSpeed, range: 0...1.5, format: "%.2fx")
        SliderRow(title: "Screen Glow & Spill", value: project.laptopScreenGlow, range: 0...1, format: "%.0f%%", multiplier: 100)
    }

    @ViewBuilder
    private var posterControls: some View {
        Toggle("Customize Wall Poster Text", isOn: project.customPosterEnabled)
        Group {
            TextField("Line 1", text: project.posterLine1)
            TextField("Line 2", text: project.posterLine2)
            TextField("Line 3", text: project.posterLine3)
            TextField("Symbol", text: project.posterSymbol)
        }
        .textFieldStyle(.roundedBorder)
        .disabled(!controller.project.customPosterEnabled)

        Text("Replaces the framed wall quote in matching perspective and room lighting.")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var cityControls: some View {
        Toggle("Twinkling Apartment Lights", isOn: project.apartmentLightsEnabled)
        SliderRow(title: "Window Activity", value: project.apartmentLightsActivity, range: 0...1, format: "%.0f%%", multiplier: 100)
        Text("Subtly turns distant apartment building windows on and off outside the rainy window.")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var particlesControls: some View {
        Toggle("Floating Warm Dust Motes", isOn: project.dustMotesEnabled)
        SliderRow(title: "Particle Density", value: project.dustMotesDensity, range: 0...1, format: "%.0f%%", multiplier: 100)
    }

    @ViewBuilder
    private var cameraControls: some View {
        Toggle("Enable Camera Motion", isOn: project.cameraEnabled)
        Toggle("Seamless Loop Curve", isOn: project.loopSeamless)
        SliderRow(title: "Breathing Zoom", value: project.cameraZoomAmount, range: 0...0.12, format: "%.1f%%", multiplier: 100)
        SliderRow(title: "Horizontal Drift", value: project.cameraPanX, range: -0.04...0.04, format: "%.1f%%", multiplier: 100)
        SliderRow(title: "Vertical Drift", value: project.cameraPanY, range: -0.04...0.04, format: "%.1f%%", multiplier: 100)
    }

    @ViewBuilder
    private var colorControls: some View {
        SliderRow(title: "Brightness", value: project.brightness, range: -0.25...0.25, format: "%+.2f")
        SliderRow(title: "Contrast", value: project.contrast, range: 0.75...1.45, format: "%.2f")
        SliderRow(title: "Saturation", value: project.saturation, range: 0.4...1.6, format: "%.2f")
        SliderRow(title: "Room Warmth", value: project.warmth, range: -0.3...0.3, format: "%+.2f")
        SliderRow(title: "Night Sky Deep Blue", value: project.nightBlueBoost, range: 0...0.5, format: "%.0f%%", multiplier: 100)
        Divider()
        SliderRow(title: "Soft Lamp Bloom", value: project.bloomStrength, range: 0...1, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Vignette", value: project.vignette, range: 0...0.85, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Film Grain", value: project.filmGrain, range: 0...0.5, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Lo-Fi Scanlines", value: project.lofiScanlines, range: 0...0.4, format: "%.0f%%", multiplier: 100)
    }

    @ViewBuilder
    private var overlayControls: some View {
        Toggle("Show Study Video Badge", isOn: project.overlayEnabled)
        TextField("Title", text: project.overlayTitle)
            .textFieldStyle(.roundedBorder)
        TextField("Subtitle", text: project.overlaySubtitle)
            .textFieldStyle(.roundedBorder)
        Toggle("Countdown Study Timer", isOn: project.showLiveTimer)
        Stepper("Timer Minutes: \(controller.project.timerStartMinutes) min", value: project.timerStartMinutes, in: 5...90, step: 5)
        Text("Automatically moves to top-left when bottom subtitles are enabled so they never overlap.")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var audioControls: some View {
        Toggle("Live Master Audio", isOn: $controller.audioEnabled)
            .toggleStyle(.switch)
        Divider()
        SliderRow(title: "Voice Narration Volume", value: project.voiceVolume, range: 0...1, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Auto-Duck Ambience", value: project.audioDucking, range: 0...0.85, format: "%.0f%%", multiplier: 100)
        Divider()
        SliderRow(title: "Rain on Glass", value: project.audioRainVolume, range: 0...1, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Synced Thunder", value: project.audioThunderVolume, range: 0...1, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Vinyl Crackle", value: project.audioVinylVolume, range: 0...1, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Warm Lo-Fi Pad", value: project.audioPadVolume, range: 0...1, format: "%.0f%%", multiplier: 100)
        Text("Audio is 100% locked to play/pause, timeline scrubbing, rain track mute/trim, and video export.")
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
