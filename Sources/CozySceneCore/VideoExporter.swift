import AVFoundation
import CoreGraphics
import CoreMedia
import Foundation

/// Exports a SceneProject to a native macOS H.264/HEVC MP4 or MOV video with properly interleaved
/// AAC stereo ambient + voice audio and frame-accurate burned-in subtitles via AVAssetWriter.
public final class VideoExporter: Sendable {
    public enum ExportFormat: String, CaseIterable, Identifiable, Sendable {
        case mp4H264 = "MP4 (H.264)"
        case movHEVC = "MOV (HEVC)"

        public var id: String { rawValue }
        public var fileType: AVFileType { self == .mp4H264 ? .mp4 : .mov }
        public var fileExtension: String { self == .mp4H264 ? "mp4" : "mov" }
        public var codec: AVVideoCodecType { self == .mp4H264 ? .h264 : .hevc }
    }

    public enum ExportError: LocalizedError {
        case writerFailed(String)
        case audioBufferAllocationFailed(OSStatus)
        case cancelled

        public var errorDescription: String? {
            switch self {
            case .writerFailed(let msg): return "Video export failed: \(msg)"
            case .audioBufferAllocationFailed(let code): return "Failed to allocate audio buffer (OSStatus \(code))."
            case .cancelled: return "Export cancelled."
            }
        }
    }

    public init() {}

    public func export(
        baseImage: CGImage,
        project: SceneProject,
        voiceTrack: VoiceAudioTrack? = nil,
        format: ExportFormat,
        includeAudio: Bool,
        outputURL: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        if FileManager.default.fileExists(atPath: outputURL.path) {
            try FileManager.default.removeItem(at: outputURL)
        }

        // Ensure even dimensions required by H.264/HEVC hardware encoders
        let exportW = max(64, project.width - (project.width % 2))
        let exportH = max(64, project.height - (project.height % 2))

        let writer = try AVAssetWriter(outputURL: outputURL, fileType: format.fileType)
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: format.codec,
            AVVideoWidthKey: exportW,
            AVVideoHeightKey: exportH,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: exportW >= 3840 ? 28_000_000 : (exportW >= 1920 ? 12_000_000 : 6_000_000),
                AVVideoMaxKeyFrameIntervalKey: project.fps * 2
            ]
        ]

        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.expectsMediaDataInRealTime = false

        let pixelBufferAttrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: exportW,
            kCVPixelBufferHeightKey as String: exportH
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: videoInput,
            sourcePixelBufferAttributes: pixelBufferAttrs
        )
        writer.add(videoInput)

        let sampleRate: Double = 44_100
        var audioInput: AVAssetWriterInput?
        if includeAudio {
            let audioSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVNumberOfChannelsKey: 2,
                AVSampleRateKey: sampleRate,
                AVEncoderBitRateKey: 192_000
            ]
            let aInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            aInput.expectsMediaDataInRealTime = false
            writer.add(aInput)
            audioInput = aInput
        }

        guard writer.startWriting() else {
            throw ExportError.writerFailed(writer.error?.localizedDescription ?? "Unable to start AVAssetWriter.")
        }
        writer.startSession(atSourceTime: .zero)

        let pcmAudio: [Float]? = includeAudio
            ? AmbientAudioEngine.renderOfflineAudioBuffer(
                project: project,
                voiceTrack: voiceTrack,
                sampleRate: sampleRate
            )
            : nil
        let audioFormatDesc: CMAudioFormatDescription? = includeAudio
            ? try Self.makeStereoFloatFormatDescription(sampleRate: sampleRate)
            : nil
        let totalAudioFrames = (pcmAudio?.count ?? 0) / 2
        var audioOffsetFrames = 0
        let audioChunkFrames = 4096

        let renderer = SceneRenderer()
        let totalVideoFrames = max(1, Int((project.duration * Double(project.fps)).rounded()))
        let renderSize = CGSize(width: exportW, height: exportH)

        do {
            for frameIdx in 0..<totalVideoFrames {
                try Task.checkCancellation()
                try await waitUntilReady(input: videoInput, writer: writer)

                let timestamp = Double(frameIdx) / Double(project.fps)
                let pts = CMTime(value: CMTimeValue(frameIdx), timescale: CMTimeScale(project.fps))

                let vOffset = (voiceTrack?.isCustomFile == true) ? project.customAudioOffset : 0.0
                let vLevel: Float = (project.voiceEnabled && voiceTrack != nil)
                    ? (voiceTrack?.level(at: timestamp - vOffset) ?? 0)
                    : 0

                if let cgFrame = renderer.renderFrame(
                    baseImage: baseImage,
                    project: project,
                    time: timestamp,
                    size: renderSize,
                    voiceLevel: vLevel
                ),
                   let pool = adaptor.pixelBufferPool,
                   let pixelBuffer = Self.makeBGRAPixelBuffer(from: cgFrame, pool: pool, width: exportW, height: exportH) {
                    if !adaptor.append(pixelBuffer, withPresentationTime: pts) {
                        throw ExportError.writerFailed(writer.error?.localizedDescription ?? "Failed to append video frame \(frameIdx).")
                    }
                }

                // Interleave audio chunks synchronized up to the current video timestamp
                if let aInput = audioInput, let pcm = pcmAudio, let fmt = audioFormatDesc {
                    let targetAudioFrame = min(totalAudioFrames, Int((timestamp + (1.0 / Double(project.fps))) * sampleRate))
                    while audioOffsetFrames < targetAudioFrame {
                        try Task.checkCancellation()
                        try await waitUntilReady(input: aInput, writer: writer)
                        let count = min(audioChunkFrames, targetAudioFrame - audioOffsetFrames)
                        let sb = try Self.makeAudioSampleBuffer(
                            pcm: pcm,
                            frameOffset: audioOffsetFrames,
                            frameCount: count,
                            sampleRate: sampleRate,
                            formatDesc: fmt
                        )
                        if !aInput.append(sb) {
                            throw ExportError.writerFailed(writer.error?.localizedDescription ?? "Failed to append audio samples.")
                        }
                        audioOffsetFrames += count
                    }
                }

                progress(Double(frameIdx + 1) / Double(totalVideoFrames) * (includeAudio ? 0.96 : 1.0))
            }

            videoInput.markAsFinished()

            if let aInput = audioInput, let pcm = pcmAudio, let fmt = audioFormatDesc {
                while audioOffsetFrames < totalAudioFrames {
                    try Task.checkCancellation()
                    try await waitUntilReady(input: aInput, writer: writer)
                    let count = min(audioChunkFrames, totalAudioFrames - audioOffsetFrames)
                    let sb = try Self.makeAudioSampleBuffer(
                        pcm: pcm,
                        frameOffset: audioOffsetFrames,
                        frameCount: count,
                        sampleRate: sampleRate,
                        formatDesc: fmt
                    )
                    if !aInput.append(sb) {
                        throw ExportError.writerFailed(writer.error?.localizedDescription ?? "Failed to append tail audio.")
                    }
                    audioOffsetFrames += count
                }
                aInput.markAsFinished()
            }

            await writer.finishWriting()
            if writer.status != .completed {
                throw ExportError.writerFailed(writer.error?.localizedDescription ?? "Writer finished with status \(writer.status.rawValue).")
            }
            progress(1.0)
        } catch {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: outputURL)
            if error is CancellationError {
                throw ExportError.cancelled
            }
            throw error
        }
    }

    private func waitUntilReady(input: AVAssetWriterInput, writer: AVAssetWriter) async throws {
        while !input.isReadyForMoreMediaData {
            try Task.checkCancellation()
            if writer.status == .failed || writer.status == .cancelled {
                throw ExportError.writerFailed(writer.error?.localizedDescription ?? "AVAssetWriter aborted.")
            }
            try await Task.sleep(nanoseconds: 4_000_000)
        }
    }

    private static func makeStereoFloatFormatDescription(sampleRate: Double) throws -> CMAudioFormatDescription {
        let channels = 2
        let bytesPerFrame = UInt32(channels * MemoryLayout<Float>.size)
        var asbd = AudioStreamBasicDescription(
            mSampleRate: sampleRate,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: bytesPerFrame,
            mFramesPerPacket: 1,
            mBytesPerFrame: bytesPerFrame,
            mChannelsPerFrame: UInt32(channels),
            mBitsPerChannel: 32,
            mReserved: 0
        )
        var formatDesc: CMAudioFormatDescription?
        let status = CMAudioFormatDescriptionCreate(
            allocator: kCFAllocatorDefault,
            asbd: &asbd,
            layoutSize: 0,
            layout: nil,
            magicCookieSize: 0,
            magicCookie: nil,
            extensions: nil,
            formatDescriptionOut: &formatDesc
        )
        guard status == noErr, let formatDesc else {
            throw ExportError.audioBufferAllocationFailed(status)
        }
        return formatDesc
    }

    private static func makeAudioSampleBuffer(
        pcm: [Float],
        frameOffset: Int,
        frameCount: Int,
        sampleRate: Double,
        formatDesc: CMAudioFormatDescription
    ) throws -> CMSampleBuffer {
        let channels = 2
        let byteCount = frameCount * channels * MemoryLayout<Float>.size

        var blockBuffer: CMBlockBuffer?
        let createStatus = CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: nil,
            blockLength: byteCount,
            blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: byteCount,
            flags: 0,
            blockBufferOut: &blockBuffer
        )
        guard createStatus == kCMBlockBufferNoErr, let blockBuffer else {
            throw ExportError.audioBufferAllocationFailed(createStatus)
        }

        let assureStatus = CMBlockBufferAssureBlockMemory(blockBuffer)
        guard assureStatus == kCMBlockBufferNoErr else {
            throw ExportError.audioBufferAllocationFailed(assureStatus)
        }

        let copyStatus: OSStatus = pcm.withUnsafeBytes { raw in
            let src = raw.baseAddress!.advanced(by: frameOffset * channels * MemoryLayout<Float>.size)
            return CMBlockBufferReplaceDataBytes(
                with: src,
                blockBuffer: blockBuffer,
                offsetIntoDestination: 0,
                dataLength: byteCount
            )
        }
        guard copyStatus == kCMBlockBufferNoErr else {
            throw ExportError.audioBufferAllocationFailed(copyStatus)
        }

        var sampleBuffer: CMSampleBuffer?
        let pts = CMTime(value: CMTimeValue(frameOffset), timescale: CMTimeScale(sampleRate))
        let sbStatus = CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: kCFAllocatorDefault,
            dataBuffer: blockBuffer,
            formatDescription: formatDesc,
            sampleCount: frameCount,
            presentationTimeStamp: pts,
            packetDescriptions: nil,
            sampleBufferOut: &sampleBuffer
        )
        guard sbStatus == noErr, let sampleBuffer else {
            throw ExportError.audioBufferAllocationFailed(sbStatus)
        }
        return sampleBuffer
    }

    private static func makeBGRAPixelBuffer(
        from image: CGImage,
        pool: CVPixelBufferPool,
        width: Int,
        height: Int
    ) -> CVPixelBuffer? {
        var pixelBuffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixelBuffer)
        guard let pb = pixelBuffer else { return nil }

        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }

        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        if let base = CVPixelBufferGetBaseAddress(pb),
           let ctx = CGContext(
               data: base,
               width: width,
               height: height,
               bitsPerComponent: 8,
               bytesPerRow: CVPixelBufferGetBytesPerRow(pb),
               space: CGColorSpaceCreateDeviceRGB(),
               bitmapInfo: bitmapInfo
           ) {
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return pb
    }
}
