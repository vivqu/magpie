import SwiftUI
import Vision

/// Decides how a photo sits in a tile of another shape, without ever cutting into a product.
enum PhotoFit: Equatable, Sendable {
    /// Covers the tile. Only plain background is cut off, or a little of a room or a person's surroundings.
    case fills
    /// Whole, on the tile's gray.
    case whole
    /// Whole, with room around it, for a picture without a background.
    case spaced

    /// The most of a room or model photo that may be cut off.
    private static let mostCut = 0.25
    private static let side = 48

    /// `shape` is the tile's width over its height.
    static func of(_ image: CGImage, in shape: Double) -> PhotoFit {
        guard let pixels = Pixels(image) else { return .whole }
        if pixels.hasClearCorners { return .spaced }
        let own = Double(image.width) / Double(image.height)
        let cut = 1 - min(own / shape, shape / own)
        if cut < 0.01 { return .fills }

        // The strips that covering the tile would cut off, a little wider so nothing ends up touching the edge.
        let strip = min(side / 2, Int((Double(side) * (cut / 2 + 0.02)).rounded(.up)))
        let isWider = own > shape
        func isCut(_ x: Int, _ y: Int) -> Bool {
            let along = isWider ? x : y
            return along < strip || along >= side - strip
        }
        let background = pixels.background
        var (busy, count) = (0, 0)
        for y in 0..<side {
            for x in 0..<side where isCut(x, y) {
                count += 1
                if pixels.difference(x, y, background) > 18 { busy += 1 }
            }
        }
        if Double(busy) < Double(count) * 0.01 { return .fills }
        // Something is in those strips. On a plain background it's likely the product itself.
        return pixels.isPlain || cut > mostCut ? .whole : .fills
    }

    /// Also looks for a person, whose photo fills its tile even in front of a plain background.
    @concurrent static func of(_ file: String, _ image: CGImage, in shape: Double) async -> PhotoFit {
        if let known = known(file, in: shape) { return known }
        var fit = of(image, in: shape)
        let own = Double(image.width) / Double(image.height)
        if fit == .whole, 1 - min(own / shape, shape / own) <= mostCut, await hasPerson(image) { fit = .fills }
        known.setObject(Known(fit), forKey: key(file, shape))
        return fit
    }

    /// What was decided earlier, so a tile that comes back into view is right from its first frame.
    static func known(_ file: String, in shape: Double) -> PhotoFit? { known.object(forKey: key(file, shape))?.fit }

    private static func key(_ file: String, _ shape: Double) -> NSString { "\(file) \(Int((shape * 100).rounded()))" as NSString }

    private static func hasPerson(_ image: CGImage) async -> Bool {
        var body = DetectHumanRectanglesRequest()
        body.upperBodyOnly = true
        if let found = try? await body.perform(on: image), found.contains(where: { $0.confidence > 0.6 }) { return true }
        let faces = try? await DetectFaceRectanglesRequest().perform(on: image)
        return faces?.contains { $0.confidence > 0.6 } ?? false
    }

    private final class Known: Sendable {
        let fit: PhotoFit
        init(_ fit: PhotoFit) { self.fit = fit }
    }

    // NSCache is safe to use from any thread.
    nonisolated(unsafe) private static let known = NSCache<NSString, Known>()

    /// The photo drawn very small, to look at its colors.
    private struct Pixels {
        private var data = [UInt8](repeating: 0, count: side * side * 4)

        init?(_ image: CGImage) {
            let drawn = data.withUnsafeMutableBytes { bytes in
                guard let context = CGContext(data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                context.interpolationQuality = .medium
                context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
                return true
            }
            if !drawn { return nil }
        }

        private func color(_ x: Int, _ y: Int) -> SIMD4<Int> {
            let start = (y * side + x) * 4
            return SIMD4(Int(data[start]), Int(data[start + 1]), Int(data[start + 2]), Int(data[start + 3]))
        }

        private var corners: [SIMD4<Int>] {
            [color(0, 0), color(side - 1, 0), color(0, side - 1), color(side - 1, side - 1)]
        }

        var hasClearCorners: Bool { corners.allSatisfy { $0.w < 20 } }

        /// The middle value of the edge's colors, which a product touching one side doesn't change.
        var background: SIMD4<Int> {
            let edge = edge
            func middle(_ channel: Int) -> Int { edge.map { $0[channel] }.sorted()[edge.count / 2] }
            return SIMD4(middle(0), middle(1), middle(2), 255)
        }

        private var edge: [SIMD4<Int>] {
            (0..<side).flatMap { [color($0, 0), color($0, side - 1), color(0, $0), color(side - 1, $0)] }
        }

        /// True for a studio photo, where most of the edge is one color.
        var isPlain: Bool {
            let (edge, background) = (edge, background)
            return Double(edge.count { Self.difference($0, background) <= 18 }) > Double(edge.count) * 0.7
        }

        func difference(_ x: Int, _ y: Int, _ other: SIMD4<Int>) -> Int { Self.difference(color(x, y), other) }

        private static func difference(_ a: SIMD4<Int>, _ b: SIMD4<Int>) -> Int {
            max(abs(a.x - b.x), abs(a.y - b.y), abs(a.z - b.z))
        }
    }
}

/// A photo on one of the wall's tiles.
struct TilePhoto: View {
    let file: String
    let size: CGSize
    @State private var image: CGImage?
    @State private var fit = PhotoFit.whole
    @State private var isMissing = false

    var body: some View {
        ZStack {
            if isMissing { MissingImage() } else { Theme.Colors.tile }
            if let image {
                Image(decorative: image, scale: 1).resizable().interpolation(.high)
                    .aspectRatio(contentMode: fit == .fills ? .fill : .fit)
                    .padding(fit == .spaced ? size.width * Theme.Size.tileInset : 0)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        // Tried again when a missing photo arrives.
        .task(id: "\(file) \(size) \(ImageCache.arrivals.count)") {
            var found = ImageCache.shared.cached(file, .small)
            if found == nil { found = await ImageCache.shared.load(file, .small) }
            let shape = size.width / size.height
            if let known = PhotoFit.known(file, in: shape) { fit = known } else if let found { fit = await PhotoFit.of(file, found, in: shape) }
            image = found
            isMissing = found == nil && !Task.isCancelled
        }
    }
}
