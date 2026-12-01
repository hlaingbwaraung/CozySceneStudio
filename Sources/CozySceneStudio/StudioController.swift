import AppKit
import Combine
import CozySceneCore
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

enum CanvasEditTool: String, CaseIterable, Identifiable {
    case select = "Select"
    case magicPick = "Magic Pick"
    case paintMask = "Paint Mask"
    case eraseMask = "Erase Mask"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .select: return "cursorarrow"
        case .magicPick: return "wand.and.rays"
        case .paintMask: return "paintbrush.pointed.fill"
        case .eraseMask: return "eraser.fill"
        }
    }
}

/// Single source of truth for CozyScene Studio state, async frame rendering,
/// timeline-locked Voice + Ambience audio playback, Subtitle synchronization, and universal Any-Object editing.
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
    @Published var selectedSection: DetailSection = .roomItems
    @Published var selectedRoomItem: RoomItemKind = .sweater
    @Published var selectedObjectTarget: EditableObjectTarget = .roomItem(.sweater) {
        didSet {
            if case .roomItem(let kind) = selectedObjectTarget {
                selectedRoomItem = kind
            }
            scheduleRender()
        }
    }
    @Published var canvasTool: CanvasEditTool = .select {
        didSet { scheduleRender() }
    }
    @Published var magicTolerance: Double = 0.22
    @Published var brushRadiusNorm: Double = 0.030
    @Published var showMaskOverlay: Bool = false {
        didSet { scheduleRender() }
    }
    @Published var isPlaying: Bool = true {
        didSet {
            lastTick = .now
            audioEngine.setPlaying(isPlaying && !showExportSheet)
            if isPlaying {
                audioEngine.seek(to: currentTime)
            }
        }
    }
    @Published var audioEnabled: Bool = false {
        didSet {
            if audioEnabled {
                audioEngine.start(
                    project: project,
                    at: currentTime,
                    playing: isPlaying && !showExportSheet,
                    voiceTrack: voiceTrack
                )
            } else {
                audioEngine.stop()
            }
        }
    }
    @Published var showHotspots: Bool = true
    @Published var showExportSheet: Bool = false {
        didSet {
            audioEngine.setPlaying(isPlaying && !showExportSheet)
        }
    }
    @Published var showUpdateSheet: Bool = false
    @Published var latestAvailableVersion: String?
    @Published var currentTime: Double = 0.0
    @Published var activePresetName: String = ScenePreset.cozyRainyNight.rawValue
    @Published var statusToast: String?

    // Synced Voice Track State
    @Published var voiceTrack: VoiceAudioTrack? {
        didSet {
            audioEngine.setVoiceTrack(voiceTrack)
            scheduleRender()
        }
    }
    @Published var isSynthesizingVoice: Bool = false
    @Published var voiceStatusText: String = "Ready — click Sync Voice to generate spoken narration"
    let availableVoices: [String] = VoiceSyncEngine.availableVoiceNames()

    private let renderer = SceneRenderer()
    private let audioEngine = AmbientAudioEngine()
    private let renderQueue = DispatchQueue(label: "com.cozyscenestudio.render", qos: .userInteractive)
    private var timerCancellable: AnyCancellable?
    private var lastTick: Date = .now
    private var isRenderingFrame = false
    private var needsAnotherRender = false
    private var syncTickCounter = 0

    var imageAspectRatio: CGFloat {
        guard let img = baseImage, img.height > 0 else { return 16.0 / 9.0 }
        return CGFloat(img.width) / CGFloat(img.height)
    }

    init() {
        self.baseImage = CozySceneResources.loadDefaultSceneImage()
        scheduleRender()
        startPlaybackClock()
        // Pre-generate default synced macOS narration in background so Voice + Subs + Scene
        // are aligned out of the box when the user turns on audio or exports!
        Task {
            await synthesizeAndSyncVoice(autoAlignTiming: true, silent: true)
        }
        // Silently check GitHub for newer versions so the bottom-left Update pill lights up automatically
        Task {
            if let latest = try? await AppUpdateHelper.fetchLatestVersion(),
               AppUpdateHelper.isNewerVersion(latest, than: CozySceneResources.appVersion) {
                self.latestAvailableVersion = latest
            }
        }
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
                    let nextTime = self.currentTime + dt
                    if nextTime >= dur {
                        self.currentTime = nextTime.truncatingRemainder(dividingBy: dur)
                        self.audioEngine.seek(to: self.currentTime)
                    } else {
                        self.currentTime = nextTime
                        self.syncTickCounter += 1
                        if self.syncTickCounter % 10 == 0 {
                            self.audioEngine.syncClock(to: self.currentTime)
                        }
                    }
                    self.scheduleRender()
                }
            }
    }

    func seek(to time: Double) {
        let clamped = min(max(0, time), max(0.01, project.duration))
        currentTime = clamped
        audioEngine.seek(to: clamped)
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
        Task {
            await synthesizeAndSyncVoice(autoAlignTiming: true, silent: true)
        }
    }

    func stopAudio() {
        audioEnabled = false
        audioEngine.stop()
    }

    /// Synthesizes every subtitle cue with macOS Speech and aligns each cue's start/end time
    /// to its exact spoken length so Voice, Subtitles, and Scene stay 100% locked together.
    func synthesizeAndSyncVoice(autoAlignTiming: Bool = true, silent: Bool = false) async {
        guard !isSynthesizingVoice else { return }
        isSynthesizingVoice = true
        voiceStatusText = "Synthesizing & aligning voice to subtitles…"

        let cues = project.subtitles
        let voiceName = project.voiceName
        let rate = project.voiceRate
        let duration = project.duration

        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try await VoiceSyncEngine.synthesizeSyncedNarration(
                    cues: cues,
                    voiceName: voiceName,
                    rateWPM: rate,
                    targetDuration: duration,
                    autoAlignTiming: autoAlignTiming
                )
            }.value

            var updated = project
            updated.subtitles = result.syncedCues
            updated.voiceEnabled = true
            updated.customAudioOffset = 0.0
            if autoAlignTiming && result.recommendedDuration > updated.duration {
                updated.duration = result.recommendedDuration
            }
            project = updated
            voiceTrack = result.track
            audioEngine.seek(to: currentTime)
            voiceStatusText = String(format: "%@ • %.1fs synced", result.track.sourceDescription, result.track.duration)
            if !silent {
                flashStatus("Synced voice & \(result.syncedCues.count) subtitles!")
            }
        } catch {
            voiceStatusText = error.localizedDescription
            if !silent {
                flashStatus(error.localizedDescription)
            }
        }
        isSynthesizingVoice = false
    }

    /// Imports an external voiceover / narration / music file (MP3, M4A, WAV, AIFF)
    /// and optionally aligns timeline duration & subtitles to it.
    func importCustomVoiceFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio, .mp3, .wav, .mpeg4Audio, .aiff]
        panel.allowsMultipleSelection = false
        panel.message = "Choose a voiceover or music track (MP3, M4A, WAV, AIFF)"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        isSynthesizingVoice = true
        voiceStatusText = "Decoding \(url.lastPathComponent)…"

        Task {
            do {
                let track = try await Task.detached(priority: .userInitiated) {
                    try await VoiceSyncEngine.loadAudioFile(url: url, targetSampleRate: 44_100)
                }.value

                var updated = project
                updated.voiceEnabled = true
                updated.customAudioOffset = 0.0
                if track.duration > 2.0 {
                    updated.duration = max(10.0, ceil(track.duration))
                    updated.subtitles = VoiceSyncEngine.fitSubtitles(updated.subtitles, toDuration: track.duration)
                }
                project = updated
                voiceTrack = track
                seek(to: 0)
                voiceStatusText = String(format: "%@ • %.1fs", track.sourceDescription, track.duration)
                flashStatus("Loaded audio: \(url.lastPathComponent) & fitted subtitles")
            } catch {
                voiceStatusText = error.localizedDescription
                flashStatus("Audio import failed: \(error.localizedDescription)")
            }
            isSynthesizingVoice = false
        }
    }

    func fitSubtitlesToCurrentDuration() {
        let span = (voiceTrack?.isCustomFile == true && (voiceTrack?.duration ?? 0) > 1.0)
            ? (voiceTrack?.duration ?? project.duration)
            : project.duration
        var updated = project
        updated.subtitles = VoiceSyncEngine.fitSubtitles(updated.subtitles, toDuration: span)
        project = updated
        flashStatus("Aligned \(updated.subtitles.count) subtitles across \(Int(span))s")
    }

    func addSubtitleCue() {
        var updated = project
        let lastEnd = updated.subtitles.map(\.endTime).max() ?? 0.5
        let start = min(max(0.2, lastEnd + 0.4), max(0.5, updated.duration - 2.0))
        let end = min(updated.duration - 0.1, start + 3.2)
        updated.subtitles.append(SubtitleCue(startTime: start, endTime: max(start + 0.5, end), text: "New subtitle line…"))
        updated.subtitlesEnabled = true
        project = updated
    }

    func deleteSubtitleCue(id: UUID) {
        var updated = project
        updated.subtitles.removeAll { $0.id == id }
        project = updated
    }

    func importSRTFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText]
        panel.allowsMultipleSelection = false
        panel.message = "Choose an .srt subtitle file"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let content = try String(contentsOf: url, encoding: .utf8)
            let cues = SubtitleSRT.parse(content)
            guard !cues.isEmpty else {
                flashStatus("No valid SRT subtitle cues found.")
                return
            }
            var updated = project
            updated.subtitles = cues
            updated.subtitlesEnabled = true
            if let lastEnd = cues.map(\.endTime).max(), lastEnd > updated.duration {
                updated.duration = ceil(lastEnd + 0.5)
            }
            project = updated
            flashStatus("Imported \(cues.count) subtitles from \(url.lastPathComponent)")
        } catch {
            flashStatus("SRT import failed: \(error.localizedDescription)")
        }
    }

    func exportSRTFile() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "\(project.name).srt"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let srt = SubtitleSRT.format(project.subtitles)
            try srt.write(to: url, atomically: true, encoding: .utf8)
            flashStatus("Exported \(url.lastPathComponent)")
        } catch {
            flashStatus("SRT export failed: \(error.localizedDescription)")
        }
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
        let vTrack = voiceTrack
        let vOffset = (vTrack?.isCustomFile == true) ? snapshotProject.customAudioOffset : 0.0
        let vLevel: Float = snapshotProject.voiceEnabled ? (vTrack?.level(at: snapshotTime - vOffset) ?? 0) : 0
        let shouldHighlight = showMaskOverlay || canvasTool == .paintMask || canvasTool == .eraseMask
        let targetForHighlight = selectedObjectTarget

        renderQueue.async { [weak self] in
            let hiMask = shouldHighlight ? r.resolveMask(for: targetForHighlight, project: snapshotProject) : nil
            let rendered = r.renderFrame(
                baseImage: img,
                project: snapshotProject,
                time: snapshotTime,
                size: renderSize,
                voiceLevel: vLevel,
                highlightedObjectMask: hiMask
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

    // MARK: - Universal "Edit Everything on Any Object" Actions

    func currentObjectEdit() -> ObjectEditSettings {
        switch selectedObjectTarget {
        case .roomItem(let kind):
            return project.objectEdit(for: kind)
        case .custom(let id):
            return project.customObjects.first(where: { $0.id == id })?.edit ?? ObjectEditSettings()
        }
    }

    func updateCurrentObjectEdit(_ edit: ObjectEditSettings) {
        var updated = project
        switch selectedObjectTarget {
        case .roomItem(let kind):
            updated.setObjectEdit(edit, for: kind)
        case .custom(let id):
            if let idx = updated.customObjects.firstIndex(where: { $0.id == id }) {
                updated.customObjects[idx].edit = edit
            }
        }
        project = updated
    }

    func selectedObjectName() -> String {
        switch selectedObjectTarget {
        case .roomItem(let kind):
            return kind.rawValue
        case .custom(let id):
            return project.customObjects.first(where: { $0.id == id })?.name ?? "Custom Object"
        }
    }

    func magicPickObject(at normPoint: CGPoint) {
        guard let img = baseImage else { return }
        let clamped = CGPoint(x: max(0.005, min(0.995, normPoint.x)), y: max(0.005, min(0.995, normPoint.y)))
        guard let res = MagicSelectionEngine.createMagicMaskPNG(
            from: img,
            seedNormalized: clamped,
            tolerance: magicTolerance
        ) else {
            flashStatus("Could not pick region at that point — try increasing Tolerance.")
            return
        }

        let palette: [UInt32] = [0x38BDF8, 0xF472B6, 0x86EFAC, 0xFBBF24, 0xC084FC, 0xFB7185]
        let defaultHex = palette[project.customObjects.count % palette.count]
        var edit = ObjectEditSettings(colorEnabled: true, color: SceneColor(hex: defaultHex), colorStrength: 0.72)
        edit.glowColor = SceneColor(hex: defaultHex)

        let layer = CustomObjectLayer(
            name: "Object \(project.customObjects.count + 1)",
            hotspot: res.centroid,
            maskPNGData: res.pngData,
            seedPoint: clamped,
            magicTolerance: magicTolerance,
            isSaturated: false,
            edit: edit
        )
        var updated = project
        updated.customObjects.append(layer)
        project = updated
        selectedSection = .roomItems
        selectedObjectTarget = .custom(layer.id)
        canvasTool = .select
        flashStatus("Picked \"\(layer.name)\" — edit Color, Tone, Glow, Motion, Text or Sticker!")
    }

    func recomputeMagicMask(for id: UUID, tolerance: Double) {
        guard let img = baseImage,
              let idx = project.customObjects.firstIndex(where: { $0.id == id }),
              let seed = project.customObjects[idx].seedPoint else { return }
        guard let res = MagicSelectionEngine.createMagicMaskPNG(
            from: img,
            seedNormalized: seed,
            tolerance: tolerance
        ) else { return }

        var updated = project
        updated.customObjects[idx].magicTolerance = tolerance
        updated.customObjects[idx].maskPNGData = res.pngData
        updated.customObjects[idx].hotspot = res.centroid
        project = updated
    }

    func paintMaskStroke(from startNorm: CGPoint, to endNorm: CGPoint, erase: Bool) {
        var updated = project
        switch selectedObjectTarget {
        case .roomItem(let kind):
            // Clone built-in mask PNG on first paint/erase edit so user can refine ANY room object pixel-by-pixel!
            var existingData = updated.roomObjectCustomMasks[kind.rawValue]
            if existingData == nil, let builtIn = renderer.resolveMask(for: .roomItem(kind), project: updated) {
                existingData = MagicSelectionEngine.encodeMaskPNG(from: builtIn)
            }
            if let res = MagicSelectionEngine.paintStrokeOnMask(
                existingPNG: existingData,
                from: startNorm,
                to: endNorm,
                brushRadiusNorm: brushRadiusNorm,
                erase: erase
            ) {
                updated.roomObjectCustomMasks[kind.rawValue] = res.pngData
                project = updated
            }
        case .custom(let id):
            guard let idx = updated.customObjects.firstIndex(where: { $0.id == id }) else { return }
            if let res = MagicSelectionEngine.paintStrokeOnMask(
                existingPNG: updated.customObjects[idx].maskPNGData,
                from: startNorm,
                to: endNorm,
                brushRadiusNorm: brushRadiusNorm,
                erase: erase
            ) {
                updated.customObjects[idx].maskPNGData = res.pngData
                if res.coverage > 0.0005 {
                    updated.customObjects[idx].hotspot = res.centroid
                }
                project = updated
            }
        }
    }

    func addCustomShapeObject(isEllipse: Bool = true) {
        let center = CGPoint(x: 0.50, y: 0.48)
        let png = MagicSelectionEngine.createShapeMaskPNG(
            centerNormalized: center,
            radiusX: 0.085,
            radiusY: 0.115,
            isEllipse: isEllipse
        )
        let edit = ObjectEditSettings(colorEnabled: true, color: SceneColor(hex: 0x38BDF8), colorStrength: 0.65)
        let layer = CustomObjectLayer(
            name: isEllipse ? "Region \(project.customObjects.count + 1)" : "Box \(project.customObjects.count + 1)",
            hotspot: center,
            maskPNGData: png,
            isSaturated: false,
            edit: edit
        )
        var updated = project
        updated.customObjects.append(layer)
        project = updated
        selectedSection = .roomItems
        selectedObjectTarget = .custom(layer.id)
        flashStatus("Added \"\(layer.name)\" — use Paint/Erase Mask to shape it anywhere!")
    }

    func addFloatingTextObject() {
        var edit = ObjectEditSettings()
        edit.textEnabled = true
        edit.text = "Cozy Vibes ✨"
        edit.textSize = 22
        edit.textColor = SceneColor(hex: 0xFFFFFF)
        edit.textBgOpacity = 0.68
        let layer = CustomObjectLayer(
            name: "Text \(project.customObjects.count + 1)",
            hotspot: CGPoint(x: 0.50, y: 0.22),
            maskPNGData: nil,
            isSaturated: false,
            edit: edit
        )
        var updated = project
        updated.customObjects.append(layer)
        project = updated
        selectedSection = .roomItems
        selectedObjectTarget = .custom(layer.id)
        flashStatus("Added floating text layer — drag Move X/Y or style in Text & Sticker!")
    }

    func importStickerForSelectedObject() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .heic, .tiff, .image]
        panel.allowsMultipleSelection = false
        panel.message = "Choose a PNG/JPG sticker, logo, or photo to place on \(selectedObjectName())"
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return }
        var edit = currentObjectEdit()
        edit.stickerPNGData = data
        updateCurrentObjectEdit(edit)
        flashStatus("Attached \(url.lastPathComponent) to \(selectedObjectName())")
    }

    func deleteCustomObject(_ id: UUID) {
        var updated = project
        updated.customObjects.removeAll { $0.id == id }
        project = updated
        selectedObjectTarget = .roomItem(.sweater)
        flashStatus("Deleted custom object")
    }

    func resetSelectedObject() {
        var updated = project
        switch selectedObjectTarget {
        case .roomItem(let kind):
            updated.setObjectEdit(ObjectEditSettings(colorEnabled: false, color: kind.defaultTintColor), for: kind)
            updated.roomObjectCustomMasks.removeValue(forKey: kind.rawValue)
        case .custom(let id):
            if let idx = updated.customObjects.firstIndex(where: { $0.id == id }) {
                updated.customObjects[idx].edit = ObjectEditSettings()
            }
        }
        project = updated
        flashStatus("Reset \(selectedObjectName())")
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
        let vOffset = (voiceTrack?.isCustomFile == true) ? project.customAudioOffset : 0.0
        let vLevel: Float = project.voiceEnabled ? (voiceTrack?.level(at: currentTime - vOffset) ?? 0) : 0
        guard let rendered = renderer.renderFrame(
            baseImage: img,
            project: project,
            time: currentTime,
            size: CGSize(width: outW, height: outH),
            voiceLevel: vLevel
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
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            if statusToast == message {
                statusToast = nil
            }
        }
    }
}
