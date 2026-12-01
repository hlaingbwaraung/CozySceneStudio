import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Pure CoreGraphics Magic Wand region-growing selector and Brush/Eraser mask editor.
/// Enables clicking or painting ANY object in ANY loaded image to produce a smooth,
/// anti-aliased `DeviceGray` PNG mask that renders identically in live preview and MP4 export.
public enum MagicSelectionEngine {
    public struct MagicMaskResult: Sendable {
        public let pngData: Data
        public let centroid: CGPoint
        public let coverage: Double
    }

    private static let workWidth = 384
    private static let workHeight = 216

    /// Click any normalized pixel `(0...1, 0...1)` on `baseImage` to generate a smooth
    /// region-grown mask covering that object (e.g. figurines, hair, lamps, books, or any custom photo object).
    public static func createMagicMaskPNG(
        from baseImage: CGImage,
        seedNormalized: CGPoint,
        tolerance: Double = 0.22,
        featherPasses: Int = 2
    ) -> MagicMaskResult? {
        let w = workWidth
        let h = workHeight
        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        let rendered: Bool = rgba.withUnsafeMutableBytes { raw in
            guard let ptr = raw.baseAddress,
                  let ctx = CGContext(
                      data: ptr,
                      width: w,
                      height: h,
                      bitsPerComponent: 8,
                      bytesPerRow: w * 4,
                      space: colorSpace,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return false }
            ctx.interpolationQuality = .high
            ctx.draw(baseImage, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard rendered else { return nil }

        let sx = min(w - 1, max(0, Int((seedNormalized.x * Double(w)).rounded())))
        let sy = min(h - 1, max(0, Int((seedNormalized.y * Double(h)).rounded())))

        // Average a tiny 3x3 patch around seed to avoid single-pixel noise/grain misfires
        var srSum = 0.0, sgSum = 0.0, sbSum = 0.0, sCount = 0.0
        for dy in -1...1 {
            for dx in -1...1 {
                let nx = min(w - 1, max(0, sx + dx))
                let ny = min(h - 1, max(0, sy + dy))
                let idx = (ny * w + nx) * 4
                srSum += Double(rgba[idx])
                sgSum += Double(rgba[idx + 1])
                sbSum += Double(rgba[idx + 2])
                sCount += 1.0
            }
        }
        let seedR = srSum / sCount
        let seedG = sgSum / sCount
        let seedB = sbSum / sCount

        let clampedTol = max(0.04, min(0.65, tolerance))
        // Perceptual RGB distance + smooth spatial locality falloff (like Quick Selection)
        // so clicked objects stay razor-sharp and NEVER bleed across warm lighting into background walls!
        let baseSeedDist = clampedTol * 255.0 * 1.10
        let maxStepDistSq = pow(max(20.0, clampedTol * 255.0 * 0.72), 2.0)
        let maxRadiusNorm = 0.065 + clampedTol * 0.45

        var mask = [UInt8](repeating: 0, count: w * h)
        var visited = [UInt8](repeating: 0, count: w * h)
        var queue = [Int]()
        queue.reserveCapacity(w * h / 6)

        let startIdx = sy * w + sx
        visited[startIdx] = 1
        mask[startIdx] = 255
        queue.append(startIdx)

        var head = 0
        var sumX = 0.0
        var sumY = 0.0
        var selectedCount = 0

        let invW = 1.0 / Double(w)
        let invH = 1.0 / Double(h)
        let dirs = [(-1, 0), (1, 0), (0, -1), (0, 1)]
        while head < queue.count {
            let cur = queue[head]
            head += 1
            let cx = cur % w
            let cy = cur / w
            sumX += Double(cx)
            sumY += Double(cy)
            selectedCount += 1

            let cOff = cur * 4
            let cr = Double(rgba[cOff])
            let cg = Double(rgba[cOff + 1])
            let cb = Double(rgba[cOff + 2])

            for (dx, dy) in dirs {
                let nx = cx + dx
                let ny = cy + dy
                guard nx >= 0, nx < w, ny >= 0, ny < h else { continue }
                let nIdx = ny * w + nx
                guard visited[nIdx] == 0 else { continue }

                let dSpatial = hypot(Double(nx - sx) * invW, Double(ny - sy) * invH)
                guard dSpatial <= maxRadiusNorm else { continue }

                let nOff = nIdx * 4
                let nr = Double(rgba[nOff])
                let ng = Double(rgba[nOff + 1])
                let nb = Double(rgba[nOff + 2])

                let falloff = max(0.0, 1.0 - pow(dSpatial / maxRadiusNorm, 1.6))
                let localSeedDist = baseSeedDist * (0.25 + 0.75 * falloff)

                // Weighted perceptual RGB distance against seed & immediate neighbor
                let drS = nr - seedR, dgS = ng - seedG, dbS = nb - seedB
                let seedDistSq = 0.30 * drS * drS + 0.59 * dgS * dgS + 0.11 * dbS * dbS
                guard seedDistSq <= localSeedDist * localSeedDist else { continue }

                let drN = nr - cr, dgN = ng - cg, dbN = nb - cb
                let stepDistSq = 0.30 * drN * drN + 0.59 * dgN * dgN + 0.11 * dbN * dbN
                guard stepDistSq <= maxStepDistSq else { continue }

                visited[nIdx] = 1
                mask[nIdx] = 255
                queue.append(nIdx)
            }
        }

        // Fill 1-pixel interior pinholes + apply soft separable feathering for silky edges
        mask = closeSmallHoles(mask, width: w, height: h)
        for _ in 0..<max(0, featherPasses) {
            mask = boxBlurGray(mask, width: w, height: h)
        }

        guard let cgMask = makeDeviceGrayImage(bytes: mask, width: w, height: h),
              let pngData = encodeMaskPNG(from: cgMask) else {
            return nil
        }

        let cxNorm = selectedCount > 0 ? (sumX / Double(selectedCount)) / Double(w) : seedNormalized.x
        let cyNorm = selectedCount > 0 ? (sumY / Double(selectedCount)) / Double(h) : seedNormalized.y
        return MagicMaskResult(
            pngData: pngData,
            centroid: CGPoint(x: max(0.04, min(0.96, cxNorm)), y: max(0.04, min(0.96, cyNorm))),
            coverage: Double(selectedCount) / Double(w * h)
        )
    }

    /// Creates a soft-edged elliptical or rounded-rect custom mask centered at `centerNormalized`.
    public static func createShapeMaskPNG(
        centerNormalized: CGPoint,
        radiusX: Double = 0.09,
        radiusY: Double = 0.12,
        isEllipse: Bool = true
    ) -> Data? {
        let w = workWidth
        let h = workHeight
        let graySpace = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w,
            space: graySpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }

        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))

        // Flip to top-left origin so centerNormalized matches screen coordinates
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)

        let rect = CGRect(
            x: (centerNormalized.x - radiusX) * Double(w),
            y: (centerNormalized.y - radiusY) * Double(h),
            width: radiusX * 2.0 * Double(w),
            height: radiusY * 2.0 * Double(h)
        )
        ctx.setFillColor(gray: 1, alpha: 1)
        if isEllipse {
            ctx.fillEllipse(in: rect)
        } else {
            let path = CGPath(roundedRect: rect, cornerWidth: 10, cornerHeight: 10, transform: nil)
            ctx.addPath(path)
            ctx.fillPath()
        }

        guard let rawImg = ctx.makeImage(),
              let rawBytes = extractGrayBytes(from: rawImg, width: w, height: h) else { return nil }
        let feathered = boxBlurGray(boxBlurGray(rawBytes, width: w, height: h), width: w, height: h)
        guard let softImg = makeDeviceGrayImage(bytes: feathered, width: w, height: h) else { return nil }
        return encodeMaskPNG(from: softImg)
    }

    /// Paints or erases a smooth circular stroke onto an existing (or brand-new) mask PNG.
    public static func paintStrokeOnMask(
        existingPNG: Data?,
        from startNorm: CGPoint,
        to endNorm: CGPoint,
        brushRadiusNorm: Double,
        erase: Bool
    ) -> MagicMaskResult? {
        let w = workWidth
        let h = workHeight
        let graySpace = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w,
            space: graySpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }

        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))

        if let data = existingPNG, let existing = decodeMaskImage(from: data) {
            ctx.draw(existing, in: CGRect(x: 0, y: 0, width: w, height: h))
        }

        // Flip to top-left origin so normalized points match UI coordinates
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)

        let p0 = CGPoint(x: startNorm.x * Double(w), y: startNorm.y * Double(h))
        let p1 = CGPoint(x: endNorm.x * Double(w), y: endNorm.y * Double(h))
        let radius = max(3.0, brushRadiusNorm * Double(w))

        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setLineWidth(radius * 2.0)
        ctx.setStrokeColor(gray: erase ? 0.0 : 1.0, alpha: 1.0)
        ctx.setFillColor(gray: erase ? 0.0 : 1.0, alpha: 1.0)

        if hypot(p1.x - p0.x, p1.y - p0.y) < 0.5 {
            ctx.fillEllipse(in: CGRect(x: p0.x - radius, y: p0.y - radius, width: radius * 2, height: radius * 2))
        } else {
            ctx.beginPath()
            ctx.move(to: p0)
            ctx.addLine(to: p1)
            ctx.strokePath()
        }

        guard let outImg = ctx.makeImage(),
              let bytes = extractGrayBytes(from: outImg, width: w, height: h),
              let pngData = encodeMaskPNG(from: outImg) else {
            return nil
        }
        let (centroid, coverage) = computeCentroidAndCoverage(bytes: bytes, width: w, height: h)
        return MagicMaskResult(pngData: pngData, centroid: centroid, coverage: coverage)
    }

    /// Decodes a mask PNG `Data` into an Apple CoreGraphics `DeviceGray` (no-alpha) `CGImage`.
    public static func decodeMaskImage(from pngData: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(pngData as CFData, nil),
              let img = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let w = img.width
        let h = img.height
        guard w > 0, h > 0 else { return nil }
        let graySpace = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w,
            space: graySpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    /// Encodes a `DeviceGray` `CGImage` into compact lossless PNG `Data`.
    public static func encodeMaskPNG(from image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            data,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    /// Computes normalized centroid `(0...1, 0...1)` of any mask `CGImage`.
    public static func maskCentroid(of mask: CGImage) -> CGPoint {
        let w = min(mask.width, 192)
        let h = min(mask.height, 108)
        guard let bytes = extractGrayBytes(from: mask, width: w, height: h) else {
            return CGPoint(x: 0.5, y: 0.5)
        }
        return computeCentroidAndCoverage(bytes: bytes, width: w, height: h).0
    }

    /// Converts an arbitrary user-loaded sticker/photo image data into a clean CGImage.
    public static func decodeStickerImage(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    // MARK: - Internal Pixel Helpers

    private static func makeDeviceGrayImage(bytes: [UInt8], width: Int, height: Int) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 8,
            bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }

    private static func extractGrayBytes(from image: CGImage, width: Int, height: Int) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: width * height)
        let ok: Bool = bytes.withUnsafeMutableBytes { raw in
            guard let ptr = raw.baseAddress,
                  let ctx = CGContext(
                      data: ptr,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: width,
                      space: CGColorSpaceCreateDeviceGray(),
                      bitmapInfo: CGImageAlphaInfo.none.rawValue
                  ) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return ok ? bytes : nil
    }

    private static func closeSmallHoles(_ src: [UInt8], width: Int, height: Int) -> [UInt8] {
        var dilated = src
        for y in 1..<(height - 1) {
            let row = y * width
            for x in 1..<(width - 1) {
                let idx = row + x
                if src[idx] == 0 {
                    var count = 0
                    if src[idx - 1] > 127 { count += 1 }
                    if src[idx + 1] > 127 { count += 1 }
                    if src[idx - width] > 127 { count += 1 }
                    if src[idx + width] > 127 { count += 1 }
                    if count >= 3 { dilated[idx] = 255 }
                }
            }
        }
        return dilated
    }

    private static func boxBlurGray(_ src: [UInt8], width: Int, height: Int) -> [UInt8] {
        var tmp = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            let row = y * width
            for x in 0..<width {
                let l = max(0, x - 1)
                let r = min(width - 1, x + 1)
                tmp[row + x] = UInt8((Int(src[row + l]) + Int(src[row + x]) + Int(src[row + r])) / 3)
            }
        }
        var dst = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            let u = max(0, y - 1) * width
            let m = y * width
            let d = min(height - 1, y + 1) * width
            for x in 0..<width {
                dst[m + x] = UInt8((Int(tmp[u + x]) + Int(tmp[m + x]) + Int(tmp[d + x])) / 3)
            }
        }
        return dst
    }

    private static func computeCentroidAndCoverage(bytes: [UInt8], width: Int, height: Int) -> (CGPoint, Double) {
        var sx = 0.0, sy = 0.0, weight = 0.0
        for y in 0..<height {
            let row = y * width
            for x in 0..<width {
                let v = Double(bytes[row + x])
                if v > 16 {
                    sx += Double(x) * v
                    sy += Double(y) * v
                    weight += v
                }
            }
        }
        guard weight > 0 else { return (CGPoint(x: 0.5, y: 0.5), 0.0) }
        let cx = max(0.04, min(0.96, (sx / weight) / Double(width)))
        let cy = max(0.04, min(0.96, (sy / weight) / Double(height)))
        let cov = (weight / 255.0) / Double(width * height)
        return (CGPoint(x: cx, y: cy), cov)
    }
}
