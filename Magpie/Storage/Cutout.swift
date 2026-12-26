import CoreGraphics
import Foundation
import ImageIO
import Vision

/// Takes the background away from a photo of a product alone, when that can be done cleanly. Apple's Vision does it on this Mac.
nonisolated enum Cutout {
    enum Reason: String, Sendable {
        case unreadable, person, background, nothing, cropped, unclean
    }

    struct Result: Sendable {
        /// The item alone, trimmed to its edges. Nil when the photo should stay as it is.
        var image: CGImage?
        /// Why there's no cutout.
        var reason: Reason?
        /// True when somebody is in the photo.
        var hasPerson = false
        /// True when what's behind the item is one even color.
        var isPlain = false
    }

    /// The photo is read at this size at most.
    static let side = 2400

    static func make(from file: URL) -> Result {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
        ] as CFDictionary) else { return Result(reason: .unreadable) }
        return make(from: image)
    }

    static func make(from image: CGImage) -> Result {
        guard let pixels = Pixels(image) else { return Result(reason: .unreadable) }
        var result = Result()
        let border = pixels.border()
        result.isPlain = border.spread < 0.045 && border.unlike < 0.02

        let handler = VNImageRequestHandler(cgImage: image)
        let people = VNDetectHumanRectanglesRequest()
        people.upperBodyOnly = true
        let faces = VNDetectFaceRectanglesRequest()
        let hands = VNDetectHumanHandPoseRequest()
        let mask = VNGenerateForegroundInstanceMaskRequest()
        for request in [people, faces, hands, mask] as [VNRequest] { try? handler.perform([request]) }
        let person = people.results?.map(\.confidence).max() ?? 0
        let face = faces.results?.map(\.confidence).max() ?? 0
        let hand = hands.results?.map(\.confidence).max() ?? 0
        result.hasPerson = person > 0.5 || face > 0.5 || hand > 0.9

        guard let found = mask.results?.first, !found.allInstances.isEmpty,
              let buffer = try? found.generateScaledMaskForImage(forInstances: found.allInstances, from: handler),
              let alpha = Alpha(buffer, width: pixels.width, height: pixels.height) else {
            result.reason = result.hasPerson ? .person : .nothing
            return result
        }
        let check = pixels.compare(alpha, background: border.color)
        if result.hasPerson { result.reason = .person }
        else if !result.isPlain { result.reason = .background }
        else if check.coverage < 0.01 { result.reason = .nothing }
        else if check.edge > 0.02 { result.reason = .cropped }
        else if check.lost > 0.004 || check.soft > 0.25 || check.halo > 0.25 { result.reason = .unclean }
        if result.reason == nil { result.image = pixels.cut(alpha) }
        return result
    }
}

/// How solid the item is at each pixel, from 0 to 1.
private nonisolated struct Alpha {
    var values: [Float]
    let width: Int, height: Int

    init?(_ buffer: CVPixelBuffer, width: Int, height: Int) {
        guard CVPixelBufferGetWidth(buffer) == width, CVPixelBufferGetHeight(buffer) == height,
              CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_OneComponent32Float else { return nil }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        values = []
        values.reserveCapacity(width * height)
        for y in 0..<height {
            values.append(contentsOf: UnsafeBufferPointer(start: (base + y * stride).assumingMemoryBound(to: Float.self), count: width))
        }
        self.width = width
        self.height = height
    }
}

/// The photo's colors in sRGB, four bytes to a pixel.
private nonisolated struct Pixels {
    var bytes: [UInt8]
    let width: Int, height: Int

    init?(_ image: CGImage) {
        width = image.width
        height = image.height
        let (width, height) = (width, height)
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        let isDrawn = bytes.withUnsafeMutableBytes { memory -> Bool in
            guard let context = CGContext(data: memory.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            // A photo that's already see-through is looked at on white.
            context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard isDrawn else { return nil }
        self.bytes = bytes
    }

    private func color(_ index: Int) -> SIMD3<Float> {
        SIMD3(Float(bytes[index * 4]), Float(bytes[index * 4 + 1]), Float(bytes[index * 4 + 2])) / 255
    }

    private static func distance(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
        let d = a - b
        return ((d * d).sum() / 3).squareRoot()
    }

    /// The color around the photo's edge, and how even it is.
    func border() -> (color: SIMD3<Float>, spread: Double, unlike: Double) {
        let inset = max(1, min(width, height) / 100)
        var colors: [SIMD3<Float>] = []
        for x in stride(from: inset, to: width - inset, by: 3) {
            colors.append(color(inset * width + x))
            colors.append(color((height - 1 - inset) * width + x))
        }
        for y in stride(from: inset, to: height - inset, by: 3) {
            colors.append(color(y * width + inset))
            colors.append(color(y * width + width - 1 - inset))
        }
        func middle(_ part: Int) -> Float { colors.map { $0[part] }.sorted()[colors.count / 2] }
        let usual = SIMD3(middle(0), middle(1), middle(2))
        let distances = colors.map { Self.distance($0, usual) }.sorted()
        return (usual, Double(distances[distances.count * 3 / 4]), Double(distances.filter { $0 > 0.12 }.count) / Double(distances.count))
    }

    struct Check {
        var coverage = 0.0, lost = 0.0, soft = 0.0, edge = 0.0, halo = 0.0
    }

    /// Compares the mask with where the photo clearly differs from its background.
    func compare(_ alpha: Alpha, background: SIMD3<Float>) -> Check {
        var (solid, soft, lost, outline, halo, onEdge) = (0, 0, 0, 0, 0, 0)
        for y in 0..<height {
            for x in 0..<width {
                let i = y * width + x
                let a = alpha.values[i]
                if a > 0.9 { solid += 1 } else if a > 0.1 { soft += 1 }
                let far = Self.distance(color(i), background)
                if a > 0.5, x > 0, y > 0, x < width - 1, y < height - 1,
                   alpha.values[i - 1] <= 0.5 || alpha.values[i + 1] <= 0.5 || alpha.values[i - width] <= 0.5 || alpha.values[i + width] <= 0.5 {
                    outline += 1
                }
                if a > 0.5, x < 3 || y < 3 || x >= width - 3 || y >= height - 3 { onEdge += 1 }
                if a > 0.9, far < 0.015 { halo += 1 }
            }
        }
        // Part of the item was missed when something bold with a hard edge is well away from the mask. Shadows are softer.
        let cell = max(4, max(width, height) / 100)
        let (across, down) = ((width + cell - 1) / cell, (height + cell - 1) / cell)
        var masked = [Bool](repeating: false, count: across * down)
        for y in 0..<height { for x in 0..<width {
            let c = y / cell * across + x / cell, i = y * width + x
            if alpha.values[i] > 0.1 { masked[c] = true }
        } }
        for y in 1..<(height - 1) { for x in 1..<(width - 1) {
            let (cx, cy, i) = (x / cell, y / cell, y * width + x)
            guard Self.distance(color(i), background) > 0.45 else { continue }
            guard max(Self.distance(color(i - 1), color(i + 1)), Self.distance(color(i - width), color(i + width))) > 0.08 else { continue }
            var near = false
            for v in max(0, cy - 1)...min(down - 1, cy + 1) { for u in max(0, cx - 1)...min(across - 1, cx + 1) where masked[v * across + u] { near = true } }
            if !near { lost += 1 }
        } }
        let total = Double(max(solid, 1))
        return Check(coverage: Double(solid) / Double(width * height), lost: Double(lost) / total,
                     soft: Double(soft) / Double(max(outline, 1)) / 100, edge: Double(onEdge) / Double((width + height) * 6), halo: Double(halo) / total)
    }

    /// The item alone, trimmed.
    func cut(_ alpha: Alpha) -> CGImage? {
        var out = bytes
        var (left, right, top, bottom) = (width, -1, height, -1)
        for y in 0..<height {
            for x in 0..<width {
                let i = y * width + x
                let a = min(1, max(0, alpha.values[i]))
                if a > 0.1 { (left, right, top, bottom) = (min(left, x), max(right, x), min(top, y), max(bottom, y)) }
                for part in 0..<3 { out[i * 4 + part] = UInt8(Float(bytes[i * 4 + part]) * a) }
                out[i * 4 + 3] = UInt8(255 * a)
            }
        }
        guard right > left, bottom > top, let provider = CGDataProvider(data: Data(out) as CFData),
              let whole = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return whole.cropping(to: CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1))
    }
}
