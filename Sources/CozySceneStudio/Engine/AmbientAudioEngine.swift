import AVFoundation
import Foundation

/// Procedural macOS ambient audio synthesizer for live preview AND offline export muxing.
/// Generates realistic rain on window glass, distant rolling thunder, subtle vinyl crackle,
/// and a soft warm lofi chord pad without requiring external audio assets.
final class AmbientAudioEngine {
    private let engine = AVAudioEngine()
    private var sourceNode: AVAudioSourceNode?
    private var isRunning = false
    private let lock = NSLock()
    private var currentProject = SceneProject()

    // Filter state for pink/brown rain noise
    private var b0: Float = 0, b1: Float = 0, b2: Float = 0
    private var lpThunder: Float = 0
    private var phase: Double = 0

    func updateProject(_ project: SceneProject) {
        lock.lock()
        currentProject = project
        lock.unlock()
    }

    func start(project: SceneProject) {
        updateProject(project)
        guard !isRunning else { return }

        let sampleRate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!

        let node = AVAudioSourceNode(format: format) { [weak self] _, _, frameCount, audioBufferList -> OSStatus in
            guard let self else { return noErr }
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            self.lock.lock()
            let proj = self.currentProject
            self.lock.unlock()

            let dt = 1.0 / sampleRate
            for frame in 0..<Int(frameCount) {
                let sample = self.synthesizeSample(at: self.phase, dt: dt, project: proj)
                self.phase += dt
                for buf in abl {
                    let ptr = buf.mData?.assumingMemoryBound(to: Float.self)
                    ptr?[frame] = sample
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
            print("AmbientAudioEngine failed to start: \(error)")
        }
    }

    func stop() {
        guard isRunning else { return }
        engine.stop()
        if let node = sourceNode {
            engine.detach(node)
            sourceNode = nil
        }
        isRunning = false
    }

    private func synthesizeSample(at t: Double, dt: Double, project: SceneProject) -> Float {
        let white = Float.random(in: -1...1)

        // Pink-filtered rain hiss + occasional glass droplet taps
        b0 = 0.997 * b0 + white * 0.029
        b1 = 0.985 * b1 + white * 0.032
        b2 = 0.950 * b2 + white * 0.048
        let rainPink = (b0 + b1 + b2 + white * 0.06) * Float(project.audioRainVolume * (0.4 + project.rainIntensity * 0.6)) * 0.42

        // Distant rolling thunder synced softly with lightning cadence
        let lightning = Float(SceneRenderer.lightningIntensity(at: t - 0.6, project: project))
        lpThunder = lpThunder * 0.992 + white * 0.008
        let thunder = lpThunder * (0.25 + lightning * 3.8) * Float(project.audioThunderVolume) * 2.2

        // Subtle vinyl/lofi crackle pops
        let pop: Float = Float.random(in: 0...1) > 0.9994 ? Float.random(in: -0.35...0.35) : 0
        let crackle = pop * Float(project.audioVinylVolume)

        // Warm lofi Fmaj9 chord pad (F3, A3, C4, E4, G4)
        let padEnv = Float(0.65 + 0.35 * sin(t * 0.35))
        let freqs: [Double] = [174.61, 220.00, 261.63, 329.63, 392.00]
        var padSum: Float = 0
        for (idx, f) in freqs.enumerated() {
            padSum += Float(sin(2.0 * .pi * f * t + Double(idx) * 0.5)) * 0.16
        }
        let pad = padSum * padEnv * Float(project.audioPadVolume) * 0.22

        return max(-0.95, min(0.95, rainPink + thunder + crackle + pad))
    }

    /// Generates an offline stereo PCM buffer for muxing directly into exported MP4/MOV video.
    static func renderOfflineAudioBuffer(project: SceneProject, sampleRate: Double = 44_100) -> [Float] {
        let totalFrames = Int(project.duration * sampleRate)
        var samples = [Float](repeating: 0, count: totalFrames * 2)
        let synth = AmbientAudioEngine()
        let dt = 1.0 / sampleRate
        for i in 0..<totalFrames {
            let t = Double(i) * dt
            let s = synth.synthesizeSample(at: t, dt: dt, project: project)
            // Smooth 0.4s fade-in and fade-out for clean looping
            var env: Float = 1.0
            if t < 0.4 { env = Float(t / 0.4) }
            else if t > project.duration - 0.4 { env = Float(max(0, (project.duration - t) / 0.4)) }
            let out = s * env
            samples[i * 2] = out
            samples[i * 2 + 1] = out
        }
        return samples
    }
}
