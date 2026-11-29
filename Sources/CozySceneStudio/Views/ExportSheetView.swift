import AppKit
import CozySceneCore
import SwiftUI
import UniformTypeIdentifiers

struct ExportSheetView: View {
    let baseImage: CGImage
    @Binding var project: SceneProject
    let voiceTrack: VoiceAudioTrack?
    @Environment(\.dismiss) private var dismiss

    @State private var selectedFormat: VideoExporter.ExportFormat = .mp4H264
    @State private var resolutionPreset: Int = 1 // 0=720p, 1=1080p, 2=4K, 3=Source Native
    @State private var includeAudio: Bool = true
    @State private var exportCompanionSRT: Bool = true
    @State private var isExporting: Bool = false
    @State private var progress: Double = 0
    @State private var exportedURL: URL?
    @State private var errorMessage: String?
    @State private var exportTask: Task<Void, Never>?

    private var exportDimensions: (Int, Int) {
        let aspect = Double(baseImage.width) / Double(max(1, baseImage.height))
        let targetH: Int
        switch resolutionPreset {
        case 0: targetH = 720
        case 2: targetH = 2160
        case 3: targetH = baseImage.height
        default: targetH = 1080
        }
        let rawW = Int((Double(targetH) * aspect).rounded())
        let evenW = max(64, rawW - (rawW % 2))
        let evenH = max(64, targetH - (targetH % 2))
        return (evenW, evenH)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "film.stack.fill")
                    .font(.title2)
                    .foregroundStyle(.cyan)
                VStack(alignment: .leading) {
                    Text("Export Study Room Video")
                        .font(.headline)
                    Text("Synced Voice, Scene, Ambience & Subtitles via AVFoundation")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            Divider()

            Form {
                Picker("Format", selection: $selectedFormat) {
                    ForEach(VideoExporter.ExportFormat.allCases) { fmt in
                        Text(fmt.rawValue).tag(fmt)
                    }
                }
                Picker("Resolution", selection: $resolutionPreset) {
                    Text("720p HD").tag(0)
                    Text("1080p Full HD").tag(1)
                    Text("2160p 4K UHD").tag(2)
                    Text("Source Native (\(baseImage.width)×\(baseImage.height))").tag(3)
                }
                HStack {
                    Text("Output Size")
                    Spacer()
                    let dims = exportDimensions
                    Text("\(dims.0) × \(dims.1)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Picker("Frame Rate", selection: $project.fps) {
                    Text("24 fps (Cinematic)").tag(24)
                    Text("30 fps (Standard)").tag(30)
                    Text("60 fps (Ultra Smooth)").tag(60)
                }
                Picker("Duration", selection: $project.duration) {
                    Text("10 seconds").tag(10.0)
                    Text("20 seconds").tag(20.0)
                    Text("30 seconds").tag(30.0)
                    Text("60 seconds").tag(60.0)
                }
                Toggle("Include Synced Voice & Rain Ambience Audio", isOn: $includeAudio)
                Toggle("Also Save Matching .srt Subtitle File", isOn: $exportCompanionSRT)
            }
            .disabled(isExporting)

            // Sync Summary Pill
            HStack(spacing: 8) {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(.cyan)
                Text(syncSummaryText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if isExporting {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: progress)
                    HStack {
                        Text("Rendering & muxing… \(Int(progress * 100))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Cancel Export", role: .destructive) {
                            exportTask?.cancel()
                        }
                        .controlSize(.small)
                    }
                }
            }

            if let exportedURL {
                HStack {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text("Exported to \(exportedURL.lastPathComponent)")
                        .font(.caption)
                        .lineLimit(1)
                    Spacer()
                    Button("Reveal in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([exportedURL])
                    }
                }
                .padding(10)
                .background(Color.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Close") {
                    exportTask?.cancel()
                    dismiss()
                }
                .disabled(isExporting)

                Button("Export Video…") {
                    chooseDestinationAndExport()
                }
                .buttonStyle(.borderedProminent)
                .disabled(isExporting)
            }
        }
        .padding(20)
        .frame(width: 470)
    }

    private var syncSummaryText: String {
        let voicePart = (project.voiceEnabled && voiceTrack != nil) ? "Voice (\(voiceTrack!.sourceDescription))" : "Rain/Lo-Fi Ambience"
        let subPart = project.subtitlesEnabled ? "\(project.subtitles.count) burned-in subtitles" : "subtitles off"
        return "Synced export: \(voicePart) + \(subPart)"
    }

    private func chooseDestinationAndExport() {
        let panel = NSSavePanel()
        let safeName = project.name.replacingOccurrences(of: "/", with: "-")
        panel.nameFieldStringValue = "\(safeName).\(selectedFormat.fileExtension)"
        panel.allowedContentTypes = selectedFormat == .mp4H264 ? [.mpeg4Movie] : [.quickTimeMovie]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        var exportProject = project
        let dims = exportDimensions
        exportProject.width = dims.0
        exportProject.height = dims.1

        isExporting = true
        errorMessage = nil
        exportedURL = nil
        progress = 0

        let format = selectedFormat
        let audio = includeAudio
        let writeSRT = exportCompanionSRT && !exportProject.subtitles.isEmpty
        let image = baseImage
        let vTrack = voiceTrack

        exportTask = Task.detached(priority: .userInitiated) {
            do {
                let exporter = VideoExporter()
                try await exporter.export(
                    baseImage: image,
                    project: exportProject,
                    voiceTrack: vTrack,
                    format: format,
                    includeAudio: audio,
                    outputURL: url
                ) { pct in
                    Task { @MainActor in
                        progress = pct
                    }
                }
                if writeSRT {
                    let srtURL = url.deletingPathExtension().appendingPathExtension("srt")
                    let srtContent = SubtitleSRT.format(exportProject.subtitles)
                    try? srtContent.write(to: srtURL, atomically: true, encoding: .utf8)
                }
                await MainActor.run {
                    isExporting = false
                    exportedURL = url
                    exportTask = nil
                }
            } catch {
                await MainActor.run {
                    isExporting = false
                    errorMessage = error.localizedDescription
                    exportTask = nil
                }
            }
        }
    }
}
