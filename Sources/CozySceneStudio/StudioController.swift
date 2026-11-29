import AppKit
import Combine
import CozySceneCore
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Single source of truth for CozyScene Studio state, async frame rendering,
/// audio lifecycle, project persistence, and PNG frame capture.
@MainActor
final class StudioController: ObservableObject {
    @Published var project: SceneProject = SceneProject() {
        didSet {
            audioEngine.updateProject(project)
            scheduleRender()
        }
    }
    @Published var baseImage: CGImage?
    @Published var previewFrame: CGImage?
    @Published var selectedSection: DetailSection = .rain
    @Published var isPlaying: Bool = true
    @Published var audioEnabled: Bool = false {
        didSet {
            if audioEnabled {
                audioEngine.start(project: project)
            } else {
                audioEngine.stop()
            }
        }
    }
    @Published var showHotspots: Bool = true
    @Published var showExportSheet: Bool = false
    @Published var currentTime: Double = 0.0
    @Published var activePresetName: String = ScenePreset.cozyRainyNight.rawValue
    @Published var statusToast: String?

    private let renderer = SceneRenderer()
    private let audioEngine = AmbientAudioEngine()
    private let renderQueue = DispatchQueue(label: "com.cozyscenestudio.render", qos: .userInteractive)
    private var timerCancellable: AnyCancellable?
    private var lastTick: Date = .now
    private var isRenderingFrame = false
    private var needsAnotherRender = false

    var imageAspectRatio: CGFloat {
        guard let img = baseImage, img.height > 0 else { return 16.0 / 9.0 }
        return CGFloat(img.width) / CGFloat(img.height)
    }

    init() {
        self.baseImage = CozySceneResources.loadDefaultSceneImage()
        scheduleRender()
        startPlaybackClock()
    }

    deinit {
        audioEngine.stop()
    }

    private func startPlaybackClock() {
        timerCancellable = Timer.publish(every: 1.0 / 30.0, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] now in
                guard let self else { return }
                let dt = min(0.1, max(0, now.timeIntervalSince(self.lastTick)))
                self.lastTick = now
                if self.isPlaying && !self.showExportSheet {
                    let dur = max(1.0, self.project.duration)
                    self.currentTime = (self.currentTime + dt).truncatingRemainder(dividingBy: dur)
                    self.scheduleRender()
                }
            }
    }

    func seek(to time: Double) {
        currentTime = min(max(0, time), max(0.01, project.duration))
        scheduleRender()
    }

    func applyPreset(_ preset: ScenePreset) {
        var copy = project
        preset.apply(to: &copy)
        project = copy
        activePresetName = preset.rawValue
        flashStatus("Applied preset: \(preset.rawValue)")
    }

    func resetSelectedSection() {
        var copy = project
        copy.resetSection(selectedSection)
        project = copy
        flashStatus("Reset \(selectedSection.rawValue)")
    }

    func resetAll() {
        project = SceneProject()
        activePresetName = ScenePreset.cozyRainyNight.rawValue
        flashStatus("Reset all scene settings")
    }

    func stopAudio() {
        audioEnabled = false
        audioEngine.stop()
    }

    /// Coalescing async frame render so SwiftUI body stays instant and never drops frames.
    func scheduleRender() {
        guard let img = baseImage else {
            previewFrame = nil
            return
        }
        if isRenderingFrame {
            needsAnotherRender = true
            return
        }
        isRenderingFrame = true
        needsAnotherRender = false

        let snapshotProject = project
        let snapshotTime = currentTime
        let aspect = max(0.25, min(4.0, imageAspectRatio))
        let previewHeight: CGFloat = 540
        let previewWidth: CGFloat = (previewHeight * aspect).rounded()
        let renderSize = CGSize(width: previewWidth, height: previewHeight)
        let r = renderer

        renderQueue.async { [weak self] in
            let rendered = r.renderFrame(
                baseImage: img,
                project: snapshotProject,
                time: snapshotTime,
                size: renderSize
            )
            DispatchQueue.main.async {
                guard let self else { return }
                if let rendered {
                    self.previewFrame = rendered
                }
                self.isRenderingFrame = false
                if self.needsAnotherRender {
                    self.scheduleRender()
                }
            }
        }
    }

    // MARK: - File Operations

    func openImagePanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .png, .jpeg, .heic, .tiff]
        panel.allowsMultipleSelection = false
        panel.message = "Choose a background scene artwork to animate"
        if panel.runModal() == .OK, let url = panel.url,
           let cgImg = CozySceneResources.loadCGImage(from: url) {
            baseImage = cgImg
            project.name = url.deletingPathExtension().lastPathComponent
            scheduleRender()
            flashStatus("Loaded \(url.lastPathComponent) (\(cgImg.width)×\(cgImg.height))")
        }
    }

    func saveSnapshotPNG() {
        guard let img = baseImage else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "\(project.name)_Frame.png"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let aspect = imageAspectRatio
        let outH: CGFloat = 1080
        let outW: CGFloat = (outH * aspect).rounded()
        guard let rendered = renderer.renderFrame(
            baseImage: img,
            project: project,
            time: currentTime,
            size: CGSize(width: outW, height: outH)
        ) else { return }

        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            return
        }
        CGImageDestinationAddImage(dest, rendered, nil)
        if CGImageDestinationFinalize(dest) {
            flashStatus("Saved PNG frame to \(url.lastPathComponent)")
        }
    }

    func saveProjectJSON() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "\(project.name).cozyscene.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(project)
            try data.write(to: url, options: .atomic)
            flashStatus("Saved project: \(url.lastPathComponent)")
        } catch {
            flashStatus("Save failed: \(error.localizedDescription)")
        }
    }

    func openProjectJSON() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let data = try Data(contentsOf: url)
            let decoded = try JSONDecoder().decode(SceneProject.self, from: data)
            project = decoded
            flashStatus("Opened project: \(url.lastPathComponent)")
        } catch {
            flashStatus("Open failed: \(error.localizedDescription)")
        }
    }

    private func flashStatus(_ message: String) {
        statusToast = message
        Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if statusToast == message {
                statusToast = nil
            }
        }
    }
}
