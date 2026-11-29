import CozySceneCore
import SwiftUI

struct TimelineViewPanel: View {
    @ObservedObject var controller: StudioController

    private let sceneTrackDefs: [(id: String, label: String, color: Color, section: DetailSection)] = [
        ("rain", "Window Rain & Storm", .cyan, .rain),
        ("lighting", "Lamps & City Lights", .orange, .lighting),
        ("steam", "Mug Steam", .pink, .steam),
        ("laptop", "Laptop Screen", .indigo, .laptop),
        ("particles", "Dust & Bokeh", .mint, .particles),
        ("camera", "Camera Motion", .blue, .camera),
        ("overlay", "Study Overlay", .green, .overlay)
    ]

    var body: some View {
        VStack(spacing: 0) {
            // Transport & timeline header bar
            HStack(spacing: 12) {
                Button {
                    controller.seek(to: 0)
                } label: {
                    Image(systemName: "backward.end.fill")
                }
                .buttonStyle(.borderless)
                .help("Rewind to start")

                Button {
                    controller.isPlaying.toggle()
                } label: {
                    Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
                        .frame(width: 20)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.space, modifiers: [])

                Text(formatTimecode(controller.currentTime) + " / " + formatTimecode(controller.project.duration))
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.primary)

                Button {
                    controller.saveSnapshotPNG()
                } label: {
                    Label("Snapshot", systemImage: "camera")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                Text("Voice, Subtitles & Scene locked to master clock • Drag clip edges to trim")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                HStack(spacing: 8) {
                    Text("Clip")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Picker("", selection: $controller.project.duration) {
                        Text("10s").tag(10.0)
                        Text("20s").tag(20.0)
                        Text("30s").tag(30.0)
                        Text("60s").tag(60.0)
                    }
                    .labelsHidden()
                    .frame(width: 68)

                    Picker("", selection: $controller.project.fps) {
                        Text("24 fps").tag(24)
                        Text("30 fps").tag(30)
                        Text("60 fps").tag(60)
                    }
                    .labelsHidden()
                    .frame(width: 78)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            // Time ruler aligned with track lanes
            timeRulerRow
                .padding(.horizontal, 12)
                .padding(.top, 4)

            // Multi-track lanes: Voice Waveform + Timed Subtitles + Scene Effect Layers
            ScrollView {
                VStack(spacing: 4) {
                    voiceWaveformRow
                    subtitlesTrackRow
                    ForEach(sceneTrackDefs, id: \.id) { track in
                        trackRow(track)
                    }
                }
                .padding(.vertical, 5)
                .padding(.horizontal, 12)
            }
        }
        .background(Color(nsColor: .underPageBackgroundColor))
    }

    private var timeRulerRow: some View {
        HStack(spacing: 10) {
            Text("SYNCED TRACKS")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 158, alignment: .leading)

            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let tickCount = 5
                ZStack(alignment: .leading) {
                    ForEach(0...tickCount, id: \.self) { idx in
                        let frac = Double(idx) / Double(tickCount)
                        let sec = frac * controller.project.duration
                        let x = frac * width
                        Text(String(format: "%.0fs", sec))
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .position(x: min(width - 14, max(12, x)), y: 7)
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { val in
                            let u = min(1.0, max(0.0, val.location.x / width))
                            controller.seek(to: u * controller.project.duration)
                        }
                )
            }
            .frame(height: 14)
        }
    }

    // MARK: - Live Voice Waveform Track

    private var voiceWaveformRow: some View {
        let range = controller.project.trackRanges["voice"] ?? TrackRange(start: 0, end: 1, muted: false)
        let dur = max(1.0, controller.project.duration)

        return HStack(spacing: 10) {
            Button {
                var r = range
                r.muted.toggle()
                controller.project.trackRanges["voice"] = r
            } label: {
                Image(systemName: range.muted ? "speaker.slash" : "waveform")
                    .font(.caption)
                    .foregroundStyle(range.muted ? Color.secondary : Color.red)
            }
            .buttonStyle(.borderless)
            .frame(width: 18)

            Button {
                controller.selectedSection = .subtitles
            } label: {
                Text("Voice Audio")
                    .font(.caption.weight(.medium))
                    .frame(width: 130, alignment: .leading)
                    .foregroundStyle(range.muted ? .secondary : .primary)
            }
            .buttonStyle(.plain)

            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let playheadX = (controller.currentTime / dur) * width

                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.red.opacity(range.muted ? 0.06 : 0.14))
                        .overlay(
                            RoundedRectangle(cornerRadius: 4)
                                .strokeBorder(Color.red.opacity(range.muted ? 0.18 : 0.45), lineWidth: 1)
                        )

                    // Render live voice RMS waveform synced directly to timeline seconds
                    if let track = controller.voiceTrack, !track.rmsEnvelope.isEmpty {
                        Canvas { gCtx, size in
                            let barCount = min(160, max(40, Int(size.width / 4)))
                            let offset = track.isCustomFile ? controller.project.customAudioOffset : 0.0
                            let color = Color.red.opacity(range.muted ? 0.25 : 0.85)
                            for b in 0..<barCount {
                                let t = (Double(b) / Double(barCount)) * dur - offset
                                let lvl = CGFloat(track.level(at: t))
                                let h = max(2, lvl * (size.height - 4))
                                let x = (CGFloat(b) / CGFloat(barCount)) * size.width
                                let rect = CGRect(x: x, y: (size.height - h) * 0.5, width: max(1.5, size.width / CGFloat(barCount) - 1), height: h)
                                gCtx.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(color))
                            }
                        }
                    } else {
                        Text("No voice track yet — click Sync Voice & Subs")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .padding(.leading, 8)
                    }

                    Rectangle()
                        .fill(Color.white)
                        .frame(width: 2)
                        .offset(x: min(width - 2, max(0, playheadX)))
                        .allowsHitTesting(false)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { val in
                            let u = min(1.0, max(0.0, val.location.x / width))
                            controller.seek(to: u * dur)
                        }
                )
            }
            .frame(height: 24)
        }
    }

    // MARK: - Timed Subtitles Cue Blocks Track

    private var subtitlesTrackRow: some View {
        let range = controller.project.trackRanges["subtitles"] ?? TrackRange(start: 0, end: 1, muted: false)
        let dur = max(1.0, controller.project.duration)

        return HStack(spacing: 10) {
            Button {
                var r = range
                r.muted.toggle()
                controller.project.trackRanges["subtitles"] = r
            } label: {
                Image(systemName: range.muted ? "eye.slash" : "captions.bubble.fill")
                    .font(.caption)
                    .foregroundStyle(range.muted ? Color.secondary : Color.yellow)
            }
            .buttonStyle(.borderless)
            .frame(width: 18)

            Button {
                controller.selectedSection = .subtitles
            } label: {
                Text("Subtitles (\(controller.project.subtitles.count))")
                    .font(.caption.weight(.medium))
                    .frame(width: 130, alignment: .leading)
                    .foregroundStyle(range.muted ? .secondary : .primary)
            }
            .buttonStyle(.plain)

            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let playheadX = (controller.currentTime / dur) * width

                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.primary.opacity(0.06))

                    ForEach(controller.project.subtitles) { cue in
                        let sx = max(0, min(1, cue.startTime / dur)) * width
                        let ex = max(0, min(1, cue.endTime / dur)) * width
                        let w = max(14, ex - sx)
                        let active = controller.currentTime >= cue.startTime && controller.currentTime <= cue.endTime

                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color.yellow.opacity(range.muted ? 0.14 : (active ? 0.55 : 0.30)))
                            .overlay(
                                RoundedRectangle(cornerRadius: 3)
                                    .strokeBorder(Color.yellow.opacity(active ? 1.0 : 0.7), lineWidth: 1)
                            )
                            .overlay(
                                Text(cue.text)
                                    .font(.system(size: 9))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .padding(.horizontal, 4),
                                alignment: .leading
                            )
                            .frame(width: w, height: 20)
                            .offset(x: sx)
                            .onTapGesture {
                                controller.selectedSection = .subtitles
                                controller.seek(to: cue.startTime)
                            }
                    }

                    Rectangle()
                        .fill(Color.white)
                        .frame(width: 2)
                        .offset(x: min(width - 2, max(0, playheadX)))
                        .allowsHitTesting(false)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { val in
                            let u = min(1.0, max(0.0, val.location.x / width))
                            controller.seek(to: u * dur)
                        }
                )
            }
            .frame(height: 24)
        }
    }

    // MARK: - Scene Layer Tracks

    private func trackRow(_ track: (id: String, label: String, color: Color, section: DetailSection)) -> some View {
        let range = controller.project.trackRanges[track.id] ?? TrackRange(start: 0, end: 1, muted: false)
        let dur = max(1.0, controller.project.duration)

        return HStack(spacing: 10) {
            Button {
                var r = range
                r.muted.toggle()
                controller.project.trackRanges[track.id] = r
            } label: {
                Image(systemName: range.muted ? "eye.slash" : "eye.fill")
                    .font(.caption)
                    .foregroundStyle(range.muted ? .secondary : track.color)
            }
            .buttonStyle(.borderless)
            .frame(width: 18)

            Button {
                controller.selectedSection = track.section
            } label: {
                Text(track.label)
                    .font(.caption)
                    .frame(width: 130, alignment: .leading)
                    .foregroundStyle(range.muted ? .secondary : .primary)
            }
            .buttonStyle(.plain)

            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let clipX = range.start * width
                let clipW = max(22, (range.end - range.start) * width)
                let playheadX = (controller.currentTime / dur) * width

                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.primary.opacity(0.06))
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { val in
                                    let u = min(1.0, max(0.0, val.location.x / width))
                                    controller.seek(to: u * dur)
                                }
                        )

                    ZStack {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(track.color.opacity(range.muted ? 0.14 : 0.36))
                            .overlay(
                                RoundedRectangle(cornerRadius: 4)
                                    .strokeBorder(track.color.opacity(range.muted ? 0.25 : 0.85), lineWidth: 1)
                            )
                            .onTapGesture(count: 2) {
                                var r = range
                                r.start = 0.0
                                r.end = 1.0
                                controller.project.trackRanges[track.id] = r
                            }

                        HStack(spacing: 0) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(track.color.opacity(0.95))
                                .frame(width: 6)
                                .contentShape(Rectangle().inset(by: -4))
                                .gesture(
                                    DragGesture(minimumDistance: 0, coordinateSpace: .named("lane-\(track.id)"))
                                        .onChanged { val in
                                            let u = min(range.end - 0.05, max(0.0, val.location.x / width))
                                            var r = range
                                            r.start = u
                                            controller.project.trackRanges[track.id] = r
                                        }
                                )

                            Spacer(minLength: 0)

                            RoundedRectangle(cornerRadius: 2)
                                .fill(track.color.opacity(0.95))
                                .frame(width: 6)
                                .contentShape(Rectangle().inset(by: -4))
                                .gesture(
                                    DragGesture(minimumDistance: 0, coordinateSpace: .named("lane-\(track.id)"))
                                        .onChanged { val in
                                            let u = max(range.start + 0.05, min(1.0, val.location.x / width))
                                            var r = range
                                            r.end = u
                                            controller.project.trackRanges[track.id] = r
                                        }
                                )
                        }
                    }
                    .frame(width: clipW)
                    .offset(x: clipX)

                    Rectangle()
                        .fill(Color.white)
                        .frame(width: 2)
                        .offset(x: min(width - 2, max(0, playheadX)))
                        .allowsHitTesting(false)
                }
                .coordinateSpace(name: "lane-\(track.id)")
            }
            .frame(height: 22)
        }
    }

    private func formatTimecode(_ seconds: Double) -> String {
        let mins = Int(seconds) / 60
        let secs = Int(seconds) % 60
        let frames = Int((seconds - floor(seconds)) * Double(controller.project.fps))
        return String(format: "%02d:%02d:%02d", mins, secs, frames)
    }
}
