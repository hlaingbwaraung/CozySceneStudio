import CozySceneCore
import SwiftUI

struct TimelineViewPanel: View {
    @Binding var project: SceneProject
    @Binding var currentTime: Double
    @Binding var isPlaying: Bool
    let onSelectSection: (DetailSection) -> Void
    let onSaveFrame: () -> Void

    private let trackDefs: [(id: String, label: String, color: Color, section: DetailSection)] = [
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
                    currentTime = 0
                } label: {
                    Image(systemName: "backward.end.fill")
                }
                .buttonStyle(.borderless)
                .help("Rewind to start")

                Button {
                    isPlaying.toggle()
                } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .frame(width: 20)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.space, modifiers: [])

                Text(formatTimecode(currentTime) + " / " + formatTimecode(project.duration))
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.primary)

                Button {
                    onSaveFrame()
                } label: {
                    Label("Snapshot", systemImage: "camera")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                Text("Drag clip edges to trim • Double-click clip to reset")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                HStack(spacing: 8) {
                    Text("Clip")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Picker("", selection: $project.duration) {
                        Text("10s").tag(10.0)
                        Text("20s").tag(20.0)
                        Text("30s").tag(30.0)
                        Text("60s").tag(60.0)
                    }
                    .labelsHidden()
                    .frame(width: 68)

                    Picker("", selection: $project.fps) {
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

            // Multi-track lanes + draggable trim handles + scrubbable playhead
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(trackDefs, id: \.id) { track in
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
            Text("TRACKS")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 158, alignment: .leading)

            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let tickCount = 5
                ZStack(alignment: .leading) {
                    ForEach(0...tickCount, id: \.self) { idx in
                        let frac = Double(idx) / Double(tickCount)
                        let sec = frac * project.duration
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
                            currentTime = u * project.duration
                        }
                )
            }
            .frame(height: 14)
        }
    }

    private func trackRow(_ track: (id: String, label: String, color: Color, section: DetailSection)) -> some View {
        let range = project.trackRanges[track.id] ?? TrackRange(start: 0, end: 1, muted: false)

        return HStack(spacing: 10) {
            Button {
                var r = range
                r.muted.toggle()
                project.trackRanges[track.id] = r
            } label: {
                Image(systemName: range.muted ? "eye.slash" : "eye.fill")
                    .font(.caption)
                    .foregroundStyle(range.muted ? .secondary : track.color)
            }
            .buttonStyle(.borderless)
            .frame(width: 18)

            Button {
                onSelectSection(track.section)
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
                let playheadX = (project.duration > 0 ? (currentTime / project.duration) : 0) * width

                ZStack(alignment: .leading) {
                    // Scrubbable background track lane
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.primary.opacity(0.06))
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { val in
                                    let u = min(1.0, max(0.0, val.location.x / width))
                                    currentTime = u * project.duration
                                }
                        )

                    // Clip bar with draggable left/right trim handles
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
                                project.trackRanges[track.id] = r
                            }

                        HStack(spacing: 0) {
                            // Left trim handle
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
                                            project.trackRanges[track.id] = r
                                        }
                                )

                            Spacer(minLength: 0)

                            // Right trim handle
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
                                            project.trackRanges[track.id] = r
                                        }
                                )
                        }
                    }
                    .frame(width: clipW)
                    .offset(x: clipX)

                    // Playhead line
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
        let frames = Int((seconds - floor(seconds)) * Double(project.fps))
        return String(format: "%02d:%02d:%02d", mins, secs, frames)
    }
}
