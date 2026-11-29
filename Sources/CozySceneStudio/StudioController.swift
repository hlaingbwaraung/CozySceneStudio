import AppKit
import Combine
import CozySceneCore
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Single source of truth for CozyScene Studio state, async frame rendering,
/// timeline-locked Voice + Ambience audio playback, Subtitle synchronization, and persistence.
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

        renderQueue.async { [weak self] in
            let rendered = r.renderFrame(
                baseImage: img,
                project: snapshotProject,
                time: snapshotTime,
                size: renderSize,
                voiceLevel: vLevel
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
