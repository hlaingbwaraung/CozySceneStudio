import AVFoundation
import CoreGraphics
import CoreMedia
import Foundation

/// Exports a SceneProject to a native macOS H.264/HEVC MP4 or MOV video with muxed ambient audio.
final class VideoExporter {
    enum ExportFormat: String, CaseIterable, Identifiable {
        case mp4H264 = "MP4 (H.264)"
        case movHEVC = "MOV (HEVC)"

        var id: String { rawValue }
        var fileType: AVFileType { self == .mp4H264 ? .mp4 : .mov }
        var fileExtension: String { self == .mp4H264 ? "mp4" : "mov" }
        var codec: AVVideoCodecType { self == .mp4H264 ? .h264 : .hevc }
    }

    func export(
        baseImage: CGImage,
        project: SceneProject,
        format: ExportFormat,
        includeAudio: Bool,
        outputURL: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        if FileManager.default.fileExists(atPath: outputURL.path) {
            try FileManager.default.removeItem(at: outputURL)
        }

        let writer = try AVAssetWriter(outputURL: outputURL, fileType: format.fileType)
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: format.codec,
            AVVideoWidthKey: project.width,
            AVVideoHeightKey: project.height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: project.width >= 3840 ? 28_000_000 : 12_000_000
            ]
        ]

        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.expectsMediaDataInRealTime = false

        let pixelBufferAttrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
            kCVPixelBufferWidthKey as String: project.width,
            kCVPixelBufferHeightKey as String: project.height
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: videoInput,
            sourcePixelBufferAttributes: pixelBufferAttrs
        )
        writer.add(videoInput)

        var audioInput: AVAssetWriterInput?
        if includeAudio {
            let audioSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVNumberOfChannelsKey: 2,
                AVSampleRateKey: 44_100,
                AVEncoderBitRateKey: 192_000
            ]
            let aInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            aInput.expectsMediaDataInRealTime = false
            writer.add(aInput)
            audioInput = aInput
        }

        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        let renderer = SceneRenderer()
        let totalFrames = max(1, Int(project.duration * Double(project.fps)))
        let renderSize = CGSize(width: project.width, height: project.height)

        for frameIdx in 0..<totalFrames {
            try Task.checkCancellation()
            while !videoInput.isReadyForMoreMediaData {
                try await Task.sleep(nanoseconds: 5_000_000)
            }

            let timestamp = Double(frameIdx) / Double(project.fps)
            let pts = CMTime(value: CMTimeValue(frameIdx), timescale: CMTimeScale(project.fps))

            if let cgFrame = renderer.renderFrame(baseImage: baseImage, project: project, time: timestamp, size: renderSize),
               let pool = adaptor.pixelBufferPool,
               let pixelBuffer = Self.makePixelBuffer(from: cgFrame, pool: pool, width: project.width, height: project.height) {
                adaptor.append(pixelBuffer, withPresentationTime: pts)
            }

            let pct = Double(frameIdx + 1) / Double(totalFrames) * (includeAudio ? 0.90 : 1.0)
            progress(pct)
        }
        videoInput.markAsFinished()

        if let audioInput {
            try await appendAmbientAudio(to: audioInput, project: project)
            audioInput.markAsFinished()
            progress(1.0)
        }

        await writer.finishWriting()
        if let err = writer.error {
            throw err
        }
    }

    private func appendAmbientAudio(to input: AVAssetWriterInput, project: SceneProject) async throws {
        let sampleRate: Double = 44_100
        let pcm = AmbientAudioEngine.renderOfflineAudioBuffer(project: project, sampleRate: sampleRate)
        let channels = 2
        let totalFrames = pcm.count / channels
        let chunkFrames = 4096

        var asbd = AudioStreamBasicDescription(
            mSampleRate: sampleRate,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: UInt32(channels * MemoryLayout<Float>.size),
            mFramesPerPacket: 1,
            mBytesPerFrame: UInt32(channels * MemoryLayout<Float>.size),
            mChannelsPerFrame: UInt32(channels),
            mBitsPerChannel: 32,
            mReserved: 0
        )
        var formatDesc: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(
            allocator: kCFAllocatorDefault,
            asbd: &asbd,
            layoutSize: 0,
            layout: nil,
            magicCookieSize: 0,
            magicCookie: nil,
            extensions: nil,
            formatDescriptionOut: &formatDesc
        )
        guard let formatDesc else { return }

        var offset = 0
        while offset < totalFrames {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            let count = min(chunkFrames, totalFrames - offset)
            let byteCount = count * channels * MemoryLayout<Float>.size

            var blockBuffer: CMBlockBuffer?
            CMBlockBufferCreateWithMemoryBlock(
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
            if let blockBuffer {
                pcm.withUnsafeBytes { raw in
                    let base = raw.baseAddress!.advanced(by: offset * channels * MemoryLayout<Float>.size)
                    CMBlockBufferReplaceDataBytes(with: base, blockBuffer: blockBuffer, offsetIntoDestination: 0, dataLength: byteCount)
                }

                var sampleBuffer: CMSampleBuffer?
                var timing = CMSampleTimingInfo(
                    duration: CMTime(value: 1, timescale: CMTimeScale(sampleRate)),
                    presentationTimeStamp: CMTime(value: CMTimeValue(offset), timescale: CMTimeScale(sampleRate)),
                    decodeTimeStamp: .invalid
                )
                CMSampleBufferCreateReady(
                    allocator: kCFAllocatorDefault,
                    dataBuffer: blockBuffer,
                    formatDescription: formatDesc,
                    sampleCount: count,
                    sampleTimingEntryCount: 1,
                    sampleTimingArray: &timing,
                    sampleSizeEntryCount: 0,
                    sampleSizeArray: nil,
                    sampleBufferOut: &sampleBuffer
                )
                if let sampleBuffer {
                    input.append(sampleBuffer)
                }
            }
            offset += count
        }
    }

    private static func makePixelBuffer(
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

        if let base = CVPixelBufferGetBaseAddress(pb),
           let ctx = CGContext(
               data: base,
               width: width,
               height: height,
               bitsPerComponent: 8,
               bytesPerRow: CVPixelBufferGetBytesPerRow(pb),
               space: CGColorSpaceCreateDeviceRGB(),
               bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue
           ) {
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return pb
    }
}
