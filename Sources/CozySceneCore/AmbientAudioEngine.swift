import AVFoundation
import Foundation

/// Procedural macOS ambient audio synthesizer for live preview AND offline video export muxing.
/// Uses lock-free stereo xorshift32 PRNG and safe sample-rate fallback so it never crashes on
/// headless/silent Macs and produces rich stereo rain, rolling thunder, vinyl crackle, and lo-fi pad.
public final class AmbientAudioEngine: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private var isRunning = false
    private let lock = NSLock()
    private var currentProject = SceneProject()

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

    public func start(project: SceneProject) {
        updateProject(project)
        guard !isRunning else { return }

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
            self.lock.unlock()

            let dt = 1.0 / sampleRate
            for frame in 0..<Int(frameCount) {
                let (left, right) = self.synthesizeStereoSample(at: self.phase, project: proj)
                self.phase += dt
                if abl.count >= 2 {
                    abl[0].mData?.assumingMemoryBound(to: Float.self)[frame] = left
                    abl[1].mData?.assumingMemoryBound(to: Float.self)[frame] = right
                } else if let first = abl.first {
                    first.mData?.assumingMemoryBound(to: Float.self)[frame] = (left + right) * 0.5
                }
            }
            return noErr
        }

        sourceNode = node
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)

        do {
            try engine.start()
            isRunning = true
        } catch {
            engine.detach(node)
            sourceNode = nil
        }
    }

    public func stop() {
        guard isRunning else { return }
        engine.stop()
        if let node = sourceNode {
            engine.detach(node)
            sourceNode = nil
        }
        isRunning = false
    }

    @inline(__always)
    private func nextUniform(_ state: inout UInt32) -> Float {
        state ^= state << 13
        state ^= state >> 17
        state ^= state << 5
        // Map UInt32 to [-1, 1]
        return (Float(state & 0x00FF_FFFF) / Float(0x0080_0000)) - 1.0
    }

    private func synthesizeStereoSample(at t: Double, project: SceneProject) -> (Float, Float) {
        let whiteL = nextUniform(&rngL)
        let whiteR = nextUniform(&rngR)

        // Decorrelated stereo pink-filtered rain hiss
        b0L = 0.997 * b0L + whiteL * 0.029
        b1L = 0.985 * b1L + whiteL * 0.032
        b2L = 0.950 * b2L + whiteL * 0.048

        b0R = 0.997 * b0R + whiteR * 0.029
        b1R = 0.985 * b1R + whiteR * 0.032
        b2R = 0.950 * b2R + whiteR * 0.048

        let rainGain: Float = project.rainEnabled
            ? Float(project.audioRainVolume * (0.4 + project.rainIntensity * 0.6)) * 0.40
            : 0
        let rainL = (b0L + b1L + b2L + whiteL * 0.05) * rainGain
        let rainR = (b0R + b1R + b2R + whiteR * 0.05) * rainGain

        // Distant rolling thunder delayed 0.55s after lightning (clamped >= 0 so no t=0 blast)
        let delayedTime = t - 0.55
        let lightning = delayedTime >= 0
            ? Float(SceneRenderer.lightningIntensity(at: delayedTime, project: project))
            : 0
        lpThunder = lpThunder * 0.993 + ((whiteL + whiteR) * 0.5) * 0.007
        let thunder = lpThunder * (0.22 + lightning * 3.8) * Float(project.audioThunderVolume) * 2.1

        // Subtle vinyl crackle pops
        let crackleGate = nextUniform(&rngL)
        let crackle: Float = crackleGate > 0.9988
            ? nextUniform(&rngR) * 0.34 * Float(project.audioVinylVolume)
            : 0

        // Warm lofi Fmaj9 chord pad (F3, A3, C4, E4, G4)
        let padEnv = Float(0.65 + 0.35 * sin(t * 0.35))
        let freqs: [Double] = [174.61, 220.00, 261.63, 329.63, 392.00]
        var padSum: Float = 0
        for (idx, f) in freqs.enumerated() {
            padSum += Float(sin(2.0 * .pi * f * t + Double(idx) * 0.5)) * 0.16
        }
        let pad = padSum * padEnv * Float(project.audioPadVolume) * 0.22

        let outL = max(-0.95, min(0.95, rainL + thunder + crackle + pad))
        let outR = max(-0.95, min(0.95, rainR + thunder + crackle * 0.7 + pad))
        return (outL, outR)
    }

    /// Generates an offline interleaved stereo Float32 PCM buffer for muxing into exported MP4/MOV video.
    public static func renderOfflineAudioBuffer(project: SceneProject, sampleRate: Double = 44_100) -> [Float] {
        let totalFrames = max(1, Int(project.duration * sampleRate))
        var samples = [Float](repeating: 0, count: totalFrames * 2)
        let synth = AmbientAudioEngine()
        let dt = 1.0 / sampleRate
        let fadeSec = min(0.4, project.duration * 0.15)
        for i in 0..<totalFrames {
            let t = Double(i) * dt
            let (l, r) = synth.synthesizeStereoSample(at: t, project: project)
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
