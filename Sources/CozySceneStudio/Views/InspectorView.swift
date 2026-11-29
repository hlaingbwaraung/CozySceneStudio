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
                case .roomItems:
                    roomItemsControls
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

    // MARK: - Per-Item Room Color Editor (Bed, Teddy, Sweater, Chair, Curtains, Wall, Desk, Mug)

    @ViewBuilder
    private var roomItemsControls: some View {
        Text("Pick any item in the room (or click its pin on the image) to recolor it while keeping shadows and shading.")
            .font(.caption)
            .foregroundStyle(.secondary)

        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
            ForEach(RoomItemKind.allCases) { item in
                let isSelected = controller.selectedRoomItem == item
                let edit = controller.project.itemEdit(for: item)
                Button {
                    controller.selectedRoomItem = item
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: item.icon)
                            .font(.caption)
                            .foregroundStyle(isSelected ? Color.white : (edit.enabled ? edit.color.swiftUIColor : Color.secondary))
                        Text(item.rawValue)
                            .font(.caption.weight(isSelected ? .semibold : .regular))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        if edit.enabled {
                            Circle()
                                .fill(edit.color.swiftUIColor)
                                .frame(width: 8, height: 8)
                                .overlay(Circle().strokeBorder(.white.opacity(0.6), lineWidth: 0.7))
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 7)
                            .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.06))
                    )
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                }
                .buttonStyle(.plain)
            }
        }

        Divider()

        let activeItem = controller.selectedRoomItem
        let editBinding = Binding<ItemColorEdit>(
            get: { controller.project.itemEdit(for: activeItem) },
            set: { controller.project.setItemEdit($0, for: activeItem) }
        )

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: activeItem.icon)
                    .foregroundStyle(editBinding.wrappedValue.color.swiftUIColor)
                Text(activeItem.rawValue)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Toggle("", isOn: editBinding.enabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }

            SceneColorPickerRow(
                title: "Item Color",
                color: Binding(
                    get: { editBinding.wrappedValue.color },
                    set: { newCol in
                        var copy = editBinding.wrappedValue
                        copy.color = newCol
                        copy.enabled = true
                        editBinding.wrappedValue = copy
                    }
                ),
                swatches: swatches(for: activeItem)
            )

            SliderRow(
                title: "Color Strength",
                value: editBinding.strength,
                range: 0.1...1.0,
                format: "%.0f%%",
                multiplier: 100
            )
            .disabled(!editBinding.wrappedValue.enabled)

            if activeItem == .mug {
                Divider()
                Toggle("Custom Text on Mug", isOn: project.mugCustomTextEnabled)
                TextField("Mug Label (e.g. COZY)", text: project.mugText)
                    .textFieldStyle(.roundedBorder)
                    .disabled(!controller.project.mugCustomTextEnabled)
                SceneColorPickerRow(
                    title: "Mug Text Color",
                    color: project.mugTextColor,
                    swatches: [0xFFFFFF, 0x1E293B, 0xFDE047, 0xF472B6, 0x38BDF8]
                )
            }
        }
        .padding(10)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
    }

    private func swatches(for item: RoomItemKind) -> [UInt32] {
        switch item {
        case .bedding:  return [0xA78BFA, 0xF472B6, 0x38BDF8, 0x34D399, 0xFB923C, 0xFACC15, 0x3B82F6, 0x475569]
        case .teddy:    return [0xD99B52, 0xFDE68A, 0x92400E, 0xF9A8D4, 0x93C5FD, 0xE2E8F0]
        case .sweater:  return [0xF5E6D8, 0xF472B6, 0x86EFAC, 0x7DD3FC, 0xC4B5FD, 0xFB7185, 0x475569, 0xFCD34D]
        case .chair:    return [0xE2E8F0, 0x334155, 0xF9A8D4, 0x93C5FD, 0x6EE7B7, 0xC4B5FD]
        case .curtains: return [0xC4B5FD, 0xFDE68A, 0xFDA4AF, 0x93C5FD, 0x86EFAC, 0x475569]
        case .wall:     return [0xE9D5FF, 0xFED7AA, 0xD1FAE5, 0xDBEAFE, 0xFCE7F3, 0x64748B]
        case .desk:     return [0xE5C199, 0xB45309, 0x78350F, 0xF1F5F9, 0xFBCFE8, 0x475569]
        case .mug:      return [0xF472B6, 0x38BDF8, 0x34D399, 0xA78BFA, 0xFACC15, 0xFB7185, 0x334155]
        }
    }

    // MARK: - Voice & Timed Subtitles Inspector

    @ViewBuilder
    private var subtitlesAndVoiceControls: some View {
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

        Toggle("Show Synced Subtitles", isOn: project.subtitlesEnabled)
        Toggle("Highlight Active Spoken Word", isOn: project.subtitleHighlightWord)
        SliderRow(title: "Subtitle Font Size", value: project.subtitleFontSize, range: 16...40, format: "%.0f pt")
        SliderRow(title: "Vertical Position", value: project.subtitleYPosition, range: 0.72...0.95, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Backdrop Opacity", value: project.subtitleBgOpacity, range: 0...1, format: "%.0f%%", multiplier: 100)
        SceneColorPickerRow(title: "Subtitle Text Color", color: project.subtitleTextColor, swatches: [0xFFFFFF, 0xFEF08A, 0xBAE6FD, 0xFBCFE8, 0xBBF7D0])
        SceneColorPickerRow(title: "Active Word Color", color: project.subtitleHighlightColor, swatches: [0xFDE047, 0x38BDF8, 0xF472B6, 0x4ADE80, 0xFB923C])
        SceneColorPickerRow(title: "Backdrop Color", color: project.subtitleBgColor, swatches: [0x0A0C18, 0x1E1B4B, 0x0F172A, 0x3B0764, 0x000000])

        Divider()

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

    // MARK: - Window Rain & Sky

    @ViewBuilder
    private var rainControls: some View {
        Toggle("Enable Window Rain (Outside Only)", isOn: project.rainEnabled)
        SliderRow(title: "Rain Intensity", value: project.rainIntensity, range: 0...1, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Fall Speed", value: project.rainSpeed, range: 0.3...2.2, format: "%.2fx")
        SliderRow(title: "Wind Tilt", value: project.rainWindAngle, range: -0.4...0.4, format: "%.0f°", multiplier: 57.2958)
        SceneColorPickerRow(title: "Rain Drop Color", color: project.rainColor, swatches: [0xC2E4FF, 0xFFFFFF, 0xA5F3FC, 0xDDD6FE, 0xFBCFE8])
        SceneColorPickerRow(title: "Night Sky Tint", color: project.skyTintColor, swatches: [0x103082, 0x0F172A, 0x3B0764, 0x164E63, 0x312E81])
        Divider()
        Toggle("Sliding Glass Droplets", isOn: project.glassDropsEnabled)
        SliderRow(title: "Droplet Density", value: project.glassDropsDensity, range: 0...1, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Window Condensation Mist", value: project.glassMist, range: 0...1, format: "%.0f%%", multiplier: 100)
        Divider()
        Toggle("Distant Lightning Flashes", isOn: project.lightningEnabled)
        SliderRow(title: "Storm Frequency", value: project.lightningFrequency, range: 0...1, format: "%.0f%%", multiplier: 100)
    }

    // MARK: - Lamps & Glow (Custom Colors!)

    @ViewBuilder
    private var lightingControls: some View {
        Toggle("Desk Lamp Glow", isOn: project.deskLampEnabled)
        SliderRow(title: "Lamp Brightness", value: project.deskLampIntensity, range: 0...1, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Lamp Warmth", value: project.deskLampWarmth, range: 0...1, format: "%.0f%%", multiplier: 100)
        Toggle("Custom Desk Lamp Color", isOn: project.deskLampCustomColorEnabled)
        if controller.project.deskLampCustomColorEnabled {
            SceneColorPickerRow(title: "Desk Lamp Color", color: project.deskLampColor, swatches: [0xFFCC78, 0xFFF7ED, 0xFDA4AF, 0xC4B5FD, 0x67E8F9, 0x86EFAC])
        }
        SliderRow(title: "Subtle Flicker", value: project.deskLampFlicker, range: 0...1, format: "%.0f%%", multiplier: 100)
        Divider()
        Toggle("Bunny Nightlight Pulse", isOn: project.bunnyLampEnabled)
        SceneColorPickerRow(title: "Bunny Glow Color", color: project.bunnyLampColor, swatches: [0xFFE885, 0xF9A8D4, 0x7DD3FC, 0x86EFAC, 0xDDD6FE, 0xFDBA74])
        SliderRow(title: "Pulse Glow Strength", value: project.bunnyLampPulse, range: 0...1, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Pulse Speed", value: project.bunnyLampSpeed, range: 0.3...2.5, format: "%.2fx")
    }

    // MARK: - Mug Color, Label Text & Rising Steam

    @ViewBuilder
    private var steamControls: some View {
        Toggle("Recolor Mug Body", isOn: project.mugEdit.enabled)
        SceneColorPickerRow(
            title: "Mug Color",
            color: Binding(
                get: { controller.project.mugEdit.color },
                set: { newCol in
                    controller.project.mugEdit.color = newCol
                    controller.project.mugEdit.enabled = true
                }
            ),
            swatches: swatches(for: .mug)
        )
        SliderRow(title: "Color Strength", value: project.mugEdit.strength, range: 0.1...1.0, format: "%.0f%%", multiplier: 100)
            .disabled(!controller.project.mugEdit.enabled)

        Divider()
        Toggle("Custom Text on Mug", isOn: project.mugCustomTextEnabled)
        TextField("Mug Text (e.g. COZY, TEA)", text: project.mugText)
            .textFieldStyle(.roundedBorder)
            .disabled(!controller.project.mugCustomTextEnabled)
        SceneColorPickerRow(title: "Mug Text Color", color: project.mugTextColor, swatches: [0xFFFFFF, 0x1E293B, 0xFDE047, 0xF472B6, 0x38BDF8])

        Divider()
        Toggle("Rising Mug Steam", isOn: project.mugSteamEnabled)
        SceneColorPickerRow(title: "Steam Color", color: project.mugSteamColor, swatches: [0xFFF5F0, 0xBAE6FD, 0xFBCFE8, 0xDDD6FE, 0xFEF08A])
        SliderRow(title: "Steam Density", value: project.mugSteamDensity, range: 0...1, format: "%.0f%%", multiplier: 100)
        SliderRow(title: "Rise Speed", value: project.mugSteamSpeed, range: 0.4...2.0, format: "%.2fx")
    }

    // MARK: - Laptop Screen (Custom Code Text + Colors!)

    @ViewBuilder
    private var laptopControls: some View {
        Toggle("Animate Laptop Code", isOn: project.laptopAnimEnabled)
        SliderRow(title: "Code Scroll Speed", value: project.laptopScrollSpeed, range: 0...1.5, format: "%.2fx")
        SliderRow(title: "Screen Glow & Spill", value: project.laptopScreenGlow, range: 0...1, format: "%.0f%%", multiplier: 100)
        SceneColorPickerRow(title: "Code & Glow Color", color: project.laptopCodeColor, swatches: [0x73C7FF, 0x4ADE80, 0xC084FC, 0xF472B6, 0xFBBF24])
        Divider()
        Toggle("Show Custom Screen Text", isOn: project.laptopCustomTextEnabled)
        SceneColorPickerRow(title: "Screen Background", color: project.laptopBgColor, swatches: [0x161E34, 0x090D16, 0x1E1B4B, 0x062C1E, 0x2B112B])
        Text("Screen Code / Notes:")
            .font(.caption)
            .foregroundStyle(.secondary)
        TextEditor(text: project.laptopCustomText)
            .font(.system(.caption, design: .monospaced))
            .frame(height: 92)
            .padding(4)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.15), lineWidth: 1))
            .disabled(!controller.project.laptopCustomTextEnabled)
    }

    // MARK: - Wall Poster (Text + Paper & Ink Colors!)

    @ViewBuilder
    private var posterControls: some View {
        Toggle("Customize Wall Poster", isOn: project.customPosterEnabled)
        Group {
            TextField("Line 1", text: project.posterLine1)
            TextField("Line 2", text: project.posterLine2)
            TextField("Line 3", text: project.posterLine3)
            TextField("Symbol", text: project.posterSymbol)
        }
        .textFieldStyle(.roundedBorder)
        .disabled(!controller.project.customPosterEnabled)

        Divider()
        SceneColorPickerRow(title: "Poster Paper Color", color: project.posterBgColor, swatches: [0xEFE0DE, 0xFFFFFF, 0xFEF3C7, 0xE0F2FE, 0xFCE7F3, 0x1E293B])
        SceneColorPickerRow(title: "Poster Text Color", color: project.posterTextColor, swatches: [0x2B2438, 0x0F172A, 0x9D174D, 0x1D4ED8, 0xFFFFFF, 0xFDE047])
    }

    // MARK: - City Windows

    @ViewBuilder
    private var cityControls: some View {
        Toggle("Twinkling Apartment Lights", isOn: project.apartmentLightsEnabled)
        SceneColorPickerRow(title: "Window Glow Color", color: project.apartmentLightsColor, swatches: [0xFFD475, 0xFFF7ED, 0x38BDF8, 0xF472B6, 0xC084FC])
        SliderRow(title: "Window Activity", value: project.apartmentLightsActivity, range: 0...1, format: "%.0f%%", multiplier: 100)
    }

    // MARK: - Dust & Bokeh

    @ViewBuilder
    private var particlesControls: some View {
        Toggle("Floating Dust Motes", isOn: project.dustMotesEnabled)
        SceneColorPickerRow(title: "Particle Color", color: project.dustMotesColor, swatches: [0xFFEBB2, 0xFFFFFF, 0xBAE6FD, 0xFBCFE8, 0xA7F3D0])
        SliderRow(title: "Particle Density", value: project.dustMotesDensity, range: 0...1, format: "%.0f%%", multiplier: 100)
    }

    // MARK: - Camera Motion

    @ViewBuilder
    private var cameraControls: some View {
        Toggle("Enable Camera Motion", isOn: project.cameraEnabled)
        Toggle("Seamless Loop Curve", isOn: project.loopSeamless)
        SliderRow(title: "Breathing Zoom", value: project.cameraZoomAmount, range: 0...0.12, format: "%.1f%%", multiplier: 100)
        SliderRow(title: "Horizontal Drift", value: project.cameraPanX, range: -0.04...0.04, format: "%.1f%%", multiplier: 100)
        SliderRow(title: "Vertical Drift", value: project.cameraPanY, range: -0.04...0.04, format: "%.1f%%", multiplier: 100)
    }

    // MARK: - Color & Film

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

    // MARK: - Study Overlay

    @ViewBuilder
    private var overlayControls: some View {
        Toggle("Show Study Video Badge", isOn: project.overlayEnabled)
        TextField("Title", text: project.overlayTitle)
            .textFieldStyle(.roundedBorder)
        TextField("Subtitle", text: project.overlaySubtitle)
            .textFieldStyle(.roundedBorder)
        SceneColorPickerRow(title: "Badge Accent Color", color: project.overlayAccentColor, swatches: [0x38BDF8, 0xF472B6, 0x4ADE80, 0xFACC15, 0xC084FC])
        SceneColorPickerRow(title: "Badge Text Color", color: project.overlayTextColor, swatches: [0xFFFFFF, 0xFEF08A, 0xBAE6FD, 0xFBCFE8])
        Toggle("Countdown Study Timer", isOn: project.showLiveTimer)
        Stepper("Timer Minutes: \(controller.project.timerStartMinutes) min", value: project.timerStartMinutes, in: 5...90, step: 5)
    }

    // MARK: - Audio Mix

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
    }
}

struct SceneColorPickerRow: View {
    let title: String
    @Binding var color: SceneColor
    let swatches: [UInt32]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.subheadline)
                Spacer()
                Text(color.hexString)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                ColorPicker(
                    "",
                    selection: Binding(
                        get: { color.swiftUIColor },
                        set: { color = SceneColor(swiftUIColor: $0) }
                    ),
                    supportsOpacity: false
                )
                .labelsHidden()
            }

            HStack(spacing: 6) {
                ForEach(swatches, id: \.self) { hex in
                    let sw = SceneColor(hex: hex)
                    let isMatch = sw.hexString == color.hexString
                    Button {
                        color = sw
                    } label: {
                        Circle()
                            .fill(sw.swiftUIColor)
                            .frame(width: 18, height: 18)
                            .overlay(
                                Circle()
                                    .strokeBorder(isMatch ? Color.white : Color.white.opacity(0.3), lineWidth: isMatch ? 2 : 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
        }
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
