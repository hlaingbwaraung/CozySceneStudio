import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ExportSheetView: View {
    let baseImage: CGImage
    @Binding var project: SceneProject
    @Environment(\.dismiss) private var dismiss

    @State private var selectedFormat: VideoExporter.ExportFormat = .mp4H264
    @State private var resolutionPreset: Int = 1 // 0=720p, 1=1080p, 2=4K
    @State private var includeAudio: Bool = true
    @State private var isExporting: Bool = false
    @State private var progress: Double = 0
    @State private var exportedURL: URL?
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "film.stack.fill")
                    .font(.title2)
                    .foregroundStyle(.cyan)
                VStack(alignment: .leading) {
                    Text("Export Study Room Video")
                        .font(.headline)
                    Text("Render animated layers & ambient audio natively via AVFoundation")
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
                    Text("1280 × 720 (HD)").tag(0)
                    Text("1920 × 1080 (Full HD)").tag(1)
                    Text("3840 × 2160 (4K UHD)").tag(2)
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
                Toggle("Include Synthesized Rain & Lo-Fi Audio", isOn: $includeAudio)
            }
            .disabled(isExporting)

            if isExporting {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: progress)
                    Text("Rendering frame-by-frame… \(Int(progress * 100))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            if let exportedURL {
                HStack {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text("Exported to \(exportedURL.lastPathComponent)")
                        .font(.caption)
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
                Button("Close") { dismiss() }
                    .disabled(isExporting)
                Button("Export Video…") {
                    chooseDestinationAndExport()
                }
                .buttonStyle(.borderedProminent)
                .disabled(isExporting)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private func chooseDestinationAndExport() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Cozy_Rainy_Night_Study.\(selectedFormat.fileExtension)"
        panel.allowedContentTypes = selectedFormat == .mp4H264 ? [.mpeg4Movie] : [.quickTimeMovie]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        var exportProject = project
        switch resolutionPreset {
        case 0: exportProject.width = 1280; exportProject.height = 720
        case 2: exportProject.width = 3840; exportProject.height = 2160
        default: exportProject.width = 1920; exportProject.height = 1080
        }

        isExporting = true
        errorMessage = nil
        exportedURL = nil
        progress = 0

        Task {
            do {
                let exporter = VideoExporter()
                try await exporter.export(
                    baseImage: baseImage,
                    project: exportProject,
                    format: selectedFormat,
                    includeAudio: includeAudio,
                    outputURL: url
                ) { pct in
                    Task { @MainActor in
                        progress = pct
                    }
                }
                await MainActor.run {
                    isExporting = false
                    exportedURL = url
                }
            } catch {
                await MainActor.run {
                    isExporting = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}
