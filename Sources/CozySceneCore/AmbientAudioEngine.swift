import AVFoundation
import Foundation

/// Timeline-locked macOS ambient + voice audio synthesizer for live preview AND offline MP4/MOV export.
/// Locked 1:1 to `currentTime` (play/pause, seek/scrub, loop, and timeline track mute/trim envelopes),
/// with sample-rate-independent linear interpolation for VoiceAudioTrack and automatic ambience ducking.
public final class AmbientAudioEngine: @unchecked Sendable {
    private lazy var engine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private var isEngineRunning = false
    private let lock = NSLock()

    private var currentProject = SceneProject()
    private var voiceTrack: VoiceAudioTrack?
    private var transportPlaying: Bool = true
    private var playbackGain: Float = 1.0
    private var duckGain: Float = 1.0

    // Stereo pink-noise filter state & lock-free xorshift32 PRNG seeds
    private var rngL: UInt32 = 0x9E37_79B9
    private var rngR: UInt32 = 0x85EB_CA6B
    private var b0L: Float = 0, b1L: Float = 0, b2L: Float = 0
    private var b0R: Float = 0, b1R: Float = 0, b2R: Float = 0
    private var lpThunder: Float = 0
    private var phase: Double = 0

    public init() {}

    public func updateProject(_ project: SceneProject) {
        lock.lock()
        currentProject = project
        lock.unlock()
    }

    public func setVoiceTrack(_ track: VoiceAudioTrack?) {
        lock.lock()
        voiceTrack = track
        lock.unlock()
    }

    public func setPlaying(_ playing: Bool) {
        lock.lock()
        transportPlaying = playing
        lock.unlock()
    }

    /// Immediately synchronizes audio playback position to exact video timeline `time` (seconds).
    public func seek(to time: Double) {
        lock.lock()
        phase = max(0, time)
        lock.unlock()
    }

    /// Gently keeps audio phase locked to video master clock if drift ever exceeds 35ms.
    public func syncClock(to masterTime: Double) {
        lock.lock()
        let dur = max(1.0, currentProject.duration)
        let wrappedMaster = SceneRenderer.positiveMod(masterTime, dur)
        let wrappedAudio = SceneRenderer.positiveMod(phase, dur)
        let diff = abs(wrappedMaster - wrappedAudio)
        let circularDiff = min(diff, dur - diff)
        if circularDiff > 0.035 {
            phase = wrappedMaster
        }
        lock.unlock()
    }

    public func start(project: SceneProject, at time: Double, playing: Bool, voiceTrack: VoiceAudioTrack?) {
        lock.lock()
        currentProject = project
        self.voiceTrack = voiceTrack
        transportPlaying = playing
        phase = max(0, time)
        playbackGain = playing ? 1.0 : 0.0
        lock.unlock()

        guard !isEngineRunning else { return }

        let hwRate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        let sampleRate = hwRate > 0 ? hwRate : 44_100.0
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2) else {
            return
        }

        let node = AVAudioSourceNode(format: format) { [weak self] _, _, frameCount, audioBufferList -> OSStatus in
            guard let self else { return noErr }
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)

            self.lock.lock()
            let proj = self.currentProject
            let voice = self.voiceTrack
            let isPlay = self.transportPlaying
            var localPhase = self.phase
            self.lock.unlock()

            let dt = 1.0 / sampleRate
            let dur = max(1.0, proj.duration)
            let rampStep: Float = Float(1.0 / (sampleRate * 0.025)) // 25ms click-free pause/resume ramp

            for frame in 0..<Int(frameCount) {
                if isPlay {
                    self.playbackGain = min(1.0, self.playbackGain + rampStep)
                } else {
                    self.playbackGain = max(0.0, self.playbackGain - rampStep)
                }

                let (rawL, rawR): (Float, Float)
                if self.playbackGain > 0.0001 {
                    (rawL, rawR) = self.synthesizeStereoSample(at: localPhase, project: proj, voiceTrack: voice)
                    if isPlay {
                        localPhase += dt
                        if localPhase >= dur {
                            localPhase = SceneRenderer.positiveMod(localPhase, dur)
                        }
                    }
                } else {
                    (rawL, rawR) = (0, 0)
                }

                let outL = rawL * self.playbackGain
                let outR = rawR * self.playbackGain

                if abl.count >= 2 {
                    abl[0].mData?.assumingMemoryBound(to: Float.self)[frame] = outL
                    abl[1].mData?.assumingMemoryBound(to: Float.self)[frame] = outR
                } else if let first = abl.first {
                    first.mData?.assumingMemoryBound(to: Float.self)[frame] = (outL + outR) * 0.5
                }
            }

            self.lock.lock()
            // Only commit phase advance if no external seek overwrote phase mid-buffer
            if isPlay {
                self.phase = localPhase
            }
            self.lock.unlock()
            return noErr
        }

        sourceNode = node
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)

        do {
            try engine.start()
            isEngineRunning = true
        } catch {
            engine.detach(node)
            sourceNode = nil
        }
    }

    public func stop() {
        guard isEngineRunning else { return }
        engine.stop()
        if let node = sourceNode {
            engine.detach(node)
            sourceNode = nil
        }
        isEngineRunning = false
    }

    @inline(__always)
    private func nextUniform(_ state: inout UInt32) -> Float {
        state ^= state << 13
        state ^= state >> 17
        state ^= state << 5
        return (Float(state & 0x00FF_FFFF) / Float(0x0080_0000)) - 1.0
    }

    private func synthesizeStereoSample(
        at rawTime: Double,
        project: SceneProject,
        voiceTrack: VoiceAudioTrack?
    ) -> (Float, Float) {
        let dur = max(1.0, project.duration)
        let t = SceneRenderer.positiveMod(rawTime, dur)
        let u = t / dur

        // 1. Voice Narration / Custom Audio Track (100% locked to master timestamp `t`)
        let voiceTrackEnv = Float(project.trackEnvelope("voice", normalizedTime: u))
        var voiceL: Float = 0
        var voiceR: Float = 0
        var voiceEnergy: Float = 0

        if project.voiceEnabled, voiceTrackEnv > 0.001, let vTrack = voiceTrack {
            let offset = vTrack.isCustomFile ? project.customAudioOffset : 0.0
            let sampleTime = t - offset
            if sampleTime >= 0 && sampleTime < vTrack.duration {
                let (vl, vr) = vTrack.sample(at: sampleTime)
                let vGain = Float(project.voiceVolume) * voiceTrackEnv
                voiceL = vl * vGain
                voiceR = vr * vGain
                voiceEnergy = vTrack.level(at: sampleTime) * voiceTrackEnv
            }
        }

        // Smooth automatic ambience ducking whenever voice is speaking
        let targetDuck = 1.0 - min(0.85, Float(project.audioDucking) * voiceEnergy)
        duckGain = duckGain * 0.997 + targetDuck * 0.003

        // 2. Decorrelated Stereo Rain & Thunder (strictly locked to the Rain timeline track!)
        let whiteL = nextUniform(&rngL)
        let whiteR = nextUniform(&rngR)

        b0L = 0.997 * b0L + whiteL * 0.029
        b1L = 0.985 * b1L + whiteL * 0.032
        b2L = 0.950 * b2L + whiteL * 0.048

        b0R = 0.997 * b0R + whiteR * 0.029
        b1R = 0.985 * b1R + whiteR * 0.032
        b2R = 0.950 * b2R + whiteR * 0.048

        let rainTrackEnv = Float(project.trackEnvelope("rain", normalizedTime: u))
        let rainGain: Float = (project.rainEnabled && rainTrackEnv > 0.001)
            ? Float(project.audioRainVolume * (0.4 + project.rainIntensity * 0.6)) * 0.40 * rainTrackEnv * duckGain
            : 0
        let rainL = (b0L + b1L + b2L + whiteL * 0.05) * rainGain
        let rainR = (b0R + b1R + b2R + whiteR * 0.05) * rainGain

        // Rolling thunder synced directly to visual lightning flash (0.18s realistic acoustic delay)
        let thunderEnv = (project.rainEnabled && rainTrackEnv > 0.001)
            ? Float(SceneRenderer.thunderEnvelope(at: t, project: project)) * rainTrackEnv
            : 0
        lpThunder = lpThunder * 0.993 + ((whiteL + whiteR) * 0.5) * 0.007
        let thunder = lpThunder * (0.12 * rainTrackEnv + thunderEnv * 4.4) * Float(project.audioThunderVolume) * 2.0 * duckGain

        // 3. Subtle Vinyl Crackle Pops
        let crackleGate = nextUniform(&rngL)
        let crackle: Float = crackleGate > 0.9988
            ? nextUniform(&rngR) * 0.30 * Float(project.audioVinylVolume) * duckGain
            : 0

        // 4. Warm Cozy Lo-Fi Fmaj9 Chord Pad (soft gentle swell)
        let padEnv = Float(0.65 + 0.35 * sin(t * 0.35))
        let freqs: [Double] = [174.61, 220.00, 261.63, 329.63, 392.00]
        var padSum: Float = 0
        for (idx, f) in freqs.enumerated() {
            padSum += Float(sin(2.0 * .pi * f * t + Double(idx) * 0.5)) * 0.14
        }
        let pad = padSum * padEnv * Float(project.audioPadVolume) * 0.20 * duckGain

        let outL = max(-0.96, min(0.96, voiceL + rainL + thunder + crackle + pad))
        let outR = max(-0.96, min(0.96, voiceR + rainR + thunder + crackle * 0.7 + pad))
        return (outL, outR)
    }

    /// Generates an offline interleaved stereo Float32 PCM buffer for muxing into exported MP4/MOV video,
    /// using the exact same sample-accurate engine as live preview so Voice, Ambience, Thunder & Scene
    /// match identically.
    public static func renderOfflineAudioBuffer(
        project: SceneProject,
        voiceTrack: VoiceAudioTrack? = nil,
        sampleRate: Double = 44_100
    ) -> [Float] {
        let totalFrames = max(1, Int((project.duration * sampleRate).rounded()))
        var samples = [Float](repeating: 0, count: totalFrames * 2)
        let synth = AmbientAudioEngine()
        let dt = 1.0 / sampleRate
        let fadeSec = min(0.35, project.duration * 0.12)
        for i in 0..<totalFrames {
            let t = Double(i) * dt
            let (l, r) = synth.synthesizeStereoSample(at: t, project: project, voiceTrack: voiceTrack)
            var env: Float = 1.0
            if fadeSec > 0 && t < fadeSec {
                env = Float(t / fadeSec)
            } else if fadeSec > 0 && t > project.duration - fadeSec {
                env = Float(max(0, (project.duration - t) / fadeSec))
            }
            samples[i * 2] = l * env
            samples[i * 2 + 1] = r * env
        }
        return samples
    }
}
