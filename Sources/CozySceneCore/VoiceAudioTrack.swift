import AVFoundation
import Foundation

/// Sample-accurate stereo Float32 voice/audio buffer locked to the video timeline.
/// Supports both:
///  1. Native macOS Speech synthesis per subtitle cue (auto-aligning subtitle timestamps to exact spoken durations!), and
///  2. Importing any custom voiceover / audio file (MP3, M4A, WAV, AIFF) decoded via AVAssetReader.
public final class VoiceAudioTrack: Sendable {
    public let sampleRate: Double
    /// Interleaved stereo Float32 PCM (`count == frameCount * 2`).
    public let samples: [Float]
    public let frameCount: Int
    public let duration: Double
    public let sourceDescription: String
    /// 30 Hz RMS loudness envelope in [0, 1] used for live audio ducking and audio-reactive visuals.
    public let rmsEnvelope: [Float]
    public let rmsRate: Double = 30.0
    public let isCustomFile: Bool

    public init(
        samples: [Float],
        sampleRate: Double = 44_100.0,
        sourceDescription: String,
        isCustomFile: Bool
    ) {
        self.sampleRate = sampleRate
        self.samples = samples
        self.frameCount = samples.count / 2
        self.duration = sampleRate > 0 ? Double(samples.count / 2) / sampleRate : 0
        self.sourceDescription = sourceDescription
        self.isCustomFile = isCustomFile
        self.rmsEnvelope = Self.computeRMSEnvelope(samples: samples, sampleRate: sampleRate, rate: 30.0)
    }

    /// Linearly interpolated stereo sample at exact timeline timestamp `time` (seconds).
    /// Guarantees identical pitch & exact sync on 44.1 kHz, 48 kHz, and 96 kHz Mac audio devices.
    @inline(__always)
    public func sample(at time: Double) -> (Float, Float) {
        guard frameCount > 1, time >= 0 else { return (0, 0) }
        let pos = time * sampleRate
        let idx = Int(pos)
        guard idx >= 0, idx < frameCount - 1 else { return (0, 0) }
        let frac = Float(pos - Double(idx))
        let i0 = idx * 2
        let i1 = (idx + 1) * 2
        let l = samples[i0] + (samples[i1] - samples[i0]) * frac
        let r = samples[i0 + 1] + (samples[i1 + 1] - samples[i0 + 1]) * frac
        return (l, r)
    }

    /// Instantaneous normalized voice loudness in [0, 1] at timestamp `time`.
    @inline(__always)
    public func level(at time: Double) -> Float {
        guard !rmsEnvelope.isEmpty, time >= 0 else { return 0 }
        let idx = Int(time * rmsRate)
        guard idx >= 0, idx < rmsEnvelope.count else { return 0 }
        return rmsEnvelope[idx]
    }

    private static func computeRMSEnvelope(samples: [Float], sampleRate: Double, rate: Double) -> [Float] {
        let totalFrames = samples.count / 2
        guard totalFrames > 0, sampleRate > 0 else { return [] }
        let step = max(1, Int(sampleRate / rate))
        let binCount = (totalFrames + step - 1) / step
        var bins = [Float](repeating: 0, count: binCount)
        for b in 0..<binCount {
            let start = b * step
            let end = min(totalFrames, start + step)
            var sumSq: Float = 0
            for f in start..<end {
                let mono = (samples[f * 2] + samples[f * 2 + 1]) * 0.5
                sumSq += mono * mono
            }
            let rms = sqrt(sumSq / Float(max(1, end - start)))
            bins[b] = min(1.0, rms * 3.8)
        }
        return bins
    }
}

/// Generates sample-accurate macOS voice narration synced 1:1 with SubtitleCue timestamps,
/// decodes custom voice/audio files, and parses/formats standard `.srt` subtitle files.
public enum VoiceSyncEngine {
    public struct SynthesisResult: Sendable {
        public let track: VoiceAudioTrack
        public let syncedCues: [SubtitleCue]
        public let recommendedDuration: Double
    }

    public enum VoiceError: LocalizedError {
        case noSubtitles
        case speechSynthesisUnavailable(String)
        case audioDecodeFailed(String)

        public var errorDescription: String? {
            switch self {
            case .noSubtitles: return "Add at least one subtitle cue to generate synced narration."
            case .speechSynthesisUnavailable(let msg): return "macOS voice synthesis failed: \(msg)"
            case .audioDecodeFailed(let msg): return "Could not decode audio file: \(msg)"
            }
        }
    }

    /// Returns available macOS system speech voice names sorted alphabetically.
    public static func availableVoiceNames() -> [String] {
        let voices = AVSpeechSynthesisVoice.speechVoices()
        var seen = Set<String>()
        var names: [String] = []
        for v in voices where !v.name.isEmpty {
            if seen.insert(v.name).inserted {
                names.append(v.name)
            }
        }
        return names.sorted()
    }

    /// Synthesizes each SubtitleCue individually via macOS `/usr/bin/say` into 44.1 kHz Float32 PCM,
    /// placing each spoken line at its exact cue start time. When `autoAlignTiming` is true,
    /// cue start/end times are automatically fitted to exact spoken durations so Voice & Subtitles
    /// match to the millisecond with zero overlap.
    public static func synthesizeSyncedNarration(
        cues: [SubtitleCue],
        voiceName: String,
        rateWPM: Double,
        targetDuration: Double,
        autoAlignTiming: Bool = true,
        gapSeconds: Double = 0.45
    ) async throws -> SynthesisResult {
        let nonEmpty = cues.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !nonEmpty.isEmpty else { throw VoiceError.noSubtitles }

        let sampleRate: Double = 44_100.0
        var renderedCues: [(cue: SubtitleCue, stereoPCM: [Float], duration: Double)] = []

        for cue in cues {
            let trimmed = cue.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                renderedCues.append((cue, [], cue.duration))
                continue
            }
            let pcm = try await renderSingleLineViaSay(
                text: trimmed,
                voiceName: voiceName,
                rateWPM: rateWPM,
                sampleRate: sampleRate
            )
            let dur = Double(pcm.count / 2) / sampleRate
            renderedCues.append((cue, pcm, max(0.35, dur)))
        }

        var syncedCues: [SubtitleCue] = []
        var cursor: Double = 0.45

        for item in renderedCues {
            var updated = item.cue
            if autoAlignTiming {
                updated.startTime = (cursor * 100).rounded() / 100.0
                updated.endTime = ((cursor + item.duration) * 100).rounded() / 100.0
                cursor = updated.endTime + gapSeconds
            } else {
                // Keep user's startTime, ensure endTime covers the spoken phrase cleanly
                updated.endTime = max(updated.startTime + 0.3, updated.startTime + item.duration)
            }
            syncedCues.append(updated)
        }

        let lastEnd = syncedCues.map(\.endTime).max() ?? targetDuration
        let recommendedDuration = max(targetDuration, ceil(lastEnd + 0.8))
        let totalFrames = Int(ceil(recommendedDuration * sampleRate))
        var timelinePCM = [Float](repeating: 0, count: max(2, totalFrames * 2))

        for (idx, item) in renderedCues.enumerated() {
            let cue = syncedCues[idx]
            let src = item.stereoPCM
            let srcFrames = src.count / 2
            guard srcFrames > 0 else { continue }

            let startFrame = max(0, Int((cue.startTime * sampleRate).rounded()))
            let fadeFrames = min(441, srcFrames / 6) // 10ms click-free fade

            for f in 0..<srcFrames {
                let dstFrame = startFrame + f
                guard dstFrame < totalFrames else { break }
                var env: Float = 1.0
                if fadeFrames > 0 && f < fadeFrames {
                    env = Float(f) / Float(fadeFrames)
                } else if fadeFrames > 0 && f >= srcFrames - fadeFrames {
                    env = Float(srcFrames - 1 - f) / Float(fadeFrames)
                }
                timelinePCM[dstFrame * 2] = max(-0.98, min(0.98, timelinePCM[dstFrame * 2] + src[f * 2] * env))
                timelinePCM[dstFrame * 2 + 1] = max(-0.98, min(0.98, timelinePCM[dstFrame * 2 + 1] + src[f * 2 + 1] * env))
            }
        }

        let label = voiceName.isEmpty ? "macOS Default Voice (Synced)" : "Voice: \(voiceName) (Synced)"
        let track = VoiceAudioTrack(
            samples: timelinePCM,
            sampleRate: sampleRate,
            sourceDescription: label,
            isCustomFile: false
        )
        return SynthesisResult(
            track: track,
            syncedCues: syncedCues,
            recommendedDuration: recommendedDuration
        )
    }

    private static func renderSingleLineViaSay(
        text: String,
        voiceName: String,
        rateWPM: Double,
        sampleRate: Double
    ) async throws -> [Float] {
        let tmpURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("cozy_say_\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: tmpURL) }

        let clampedRate = Int(max(100, min(260, rateWPM.rounded())))
        var args: [String] = []
        if !voiceName.isEmpty {
            args += ["-v", voiceName]
        }
        args += ["-r", "\(clampedRate)", "-o", tmpURL.path, "--data-format=LEF32@\(Int(sampleRate))", text]

        var exitCode = runSayProcess(arguments: args)
        if exitCode != 0 && !voiceName.isEmpty {
            // Fallback to system default voice if selected voice name isn't installed
            let fallbackArgs = ["-r", "\(clampedRate)", "-o", tmpURL.path, "--data-format=LEF32@\(Int(sampleRate))", text]
            exitCode = runSayProcess(arguments: fallbackArgs)
        }
        guard exitCode == 0, FileManager.default.fileExists(atPath: tmpURL.path) else {
            throw VoiceError.speechSynthesisUnavailable("say exited with status \(exitCode)")
        }

        let decoded = try await loadAudioFile(url: tmpURL, targetSampleRate: sampleRate)
        return trimSilence(stereoPCM: decoded.samples, sampleRate: sampleRate)
    }

    private static func runSayProcess(arguments: [String]) -> Int32 {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        proc.arguments = arguments
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus
        } catch {
            return -1
        }
    }

    /// Trims leading and trailing dead silence from synthesized speech so subtitle start/end
    /// lands crisply right on the first and last spoken syllable!
    private static func trimSilence(stereoPCM: [Float], sampleRate: Double) -> [Float] {
        let frames = stereoPCM.count / 2
        guard frames > 0 else { return stereoPCM }
        let threshold: Float = 0.008
        var first = 0
        while first < frames {
            let amp = max(abs(stereoPCM[first * 2]), abs(stereoPCM[first * 2 + 1]))
            if amp > threshold { break }
            first += 1
        }
        var last = frames - 1
        while last > first {
            let amp = max(abs(stereoPCM[last * 2]), abs(stereoPCM[last * 2 + 1]))
            if amp > threshold { break }
            last -= 1
        }
        let pad = Int(sampleRate * 0.03) // 30ms natural breath padding
        let start = max(0, first - pad)
        let end = min(frames - 1, last + pad)
        guard end > start else { return stereoPCM }
        return Array(stereoPCM[(start * 2)...(end * 2 + 1)])
    }

    /// Decodes any macOS-supported audio file (MP3, M4A, AAC, WAV, AIFF, CAF) into
    /// stereo 44.1 kHz interleaved Float32 PCM using AVAssetReader.
    public static func loadAudioFile(
        url: URL,
        targetSampleRate: Double = 44_100.0
    ) async throws -> VoiceAudioTrack {
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        guard let audioTrack = tracks.first else {
            throw VoiceError.audioDecodeFailed("No audio track found in \(url.lastPathComponent).")
        }

        let reader = try AVAssetReader(asset: asset)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: targetSampleRate,
            AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]
        let output = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: settings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else {
            throw VoiceError.audioDecodeFailed("AVAssetReader cannot read audio track.")
        }
        reader.add(output)
        guard reader.startReading() else {
            throw VoiceError.audioDecodeFailed(reader.error?.localizedDescription ?? "Failed to start AVAssetReader.")
        }

        var pcm: [Float] = []
        while reader.status == .reading, let sampleBuffer = output.copyNextSampleBuffer() {
            if let block = CMSampleBufferGetDataBuffer(sampleBuffer) {
                var length = 0
                var dataPtr: UnsafeMutablePointer<Int8>?
                let status = CMBlockBufferGetDataPointer(
                    block,
                    atOffset: 0,
                    lengthAtOffsetOut: nil,
                    totalLengthOut: &length,
                    dataPointerOut: &dataPtr
                )
                if status == kCMBlockBufferNoErr, let ptr = dataPtr, length > 0 {
                    let floatCount = length / MemoryLayout<Float>.size
                    ptr.withMemoryRebound(to: Float.self, capacity: floatCount) { floatPtr in
                        pcm.append(contentsOf: UnsafeBufferPointer(start: floatPtr, count: floatCount))
                    }
                }
            }
            CMSampleBufferInvalidate(sampleBuffer)
        }

        if reader.status == .failed {
            throw VoiceError.audioDecodeFailed(reader.error?.localizedDescription ?? "Decode failed.")
        }

        return VoiceAudioTrack(
            samples: pcm,
            sampleRate: targetSampleRate,
            sourceDescription: url.lastPathComponent,
            isCustomFile: true
        )
    }

    /// Evenly distributes existing subtitle cues across `totalDuration` (useful after loading custom audio).
    public static func fitSubtitles(_ cues: [SubtitleCue], toDuration totalDuration: Double) -> [SubtitleCue] {
        guard !cues.isEmpty, totalDuration > 1.0 else { return cues }
        let leadIn = min(0.5, totalDuration * 0.03)
        let leadOut = min(0.5, totalDuration * 0.03)
        let usable = max(1.0, totalDuration - leadIn - leadOut)
        let gap = min(0.35, usable / Double(max(1, cues.count * 6)))
        let totalWeights = cues.reduce(0.0) { $0 + Double(max(8, $1.text.count)) }
        let speechBudget = max(0.5, usable - gap * Double(max(0, cues.count - 1)))

        var out: [SubtitleCue] = []
        var cursor = leadIn
        for cue in cues {
            let weight = Double(max(8, cue.text.count)) / max(1.0, totalWeights)
            let span = max(0.6, speechBudget * weight)
            var copy = cue
            copy.startTime = (cursor * 100).rounded() / 100.0
            copy.endTime = (min(totalDuration - 0.1, cursor + span) * 100).rounded() / 100.0
            out.append(copy)
            cursor = copy.endTime + gap
        }
        return out
    }
}

/// Standard `.srt` SubRip subtitle parser & exporter.
public enum SubtitleSRT {
    public static func parse(_ content: String) -> [SubtitleCue] {
        let normalized = content
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let blocks = normalized.components(separatedBy: "\n\n")
        var cues: [SubtitleCue] = []

        for block in blocks {
            let lines = block
                .split(separator: "\n", omittingEmptySubsequences: true)
                .map { String($0).trimmingCharacters(in: .whitespaces) }
            guard let arrowIdx = lines.firstIndex(where: { $0.contains("-->") }) else { continue }
            let parts = lines[arrowIdx].components(separatedBy: "-->")
            guard parts.count == 2,
                  let start = parseTimestamp(parts[0]),
                  let end = parseTimestamp(parts[1]) else { continue }
            let textLines = lines.dropFirst(arrowIdx + 1)
            let text = textLines.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            cues.append(SubtitleCue(startTime: start, endTime: max(start + 0.25, end), text: text))
        }
        return cues.sorted { $0.startTime < $1.startTime }
    }

    public static func format(_ cues: [SubtitleCue]) -> String {
        let sorted = cues.sorted { $0.startTime < $1.startTime }
        return sorted.enumerated().map { idx, cue in
            "\(idx + 1)\n\(formatTimestamp(cue.startTime)) --> \(formatTimestamp(cue.endTime))\n\(cue.text)\n"
        }.joined(separator: "\n")
    }

    private static func parseTimestamp(_ raw: String) -> Double? {
        let cleaned = raw.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        let parts = cleaned.split(separator: ":")
        guard parts.count == 3,
              let h = Double(parts[0]),
              let m = Double(parts[1]),
              let s = Double(parts[2]) else { return nil }
        return h * 3600.0 + m * 60.0 + s
    }

    private static func formatTimestamp(_ seconds: Double) -> String {
        let clamped = max(0, seconds)
        let totalMs = Int((clamped * 1000.0).rounded())
        let ms = totalMs % 1000
        let totalSec = totalMs / 1000
        let s = totalSec % 60
        let m = (totalSec / 60) % 60
        let h = totalSec / 3600
        return String(format: "%02d:%02d:%02d,%03d", h, m, s, ms)
    }
}
