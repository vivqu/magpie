import CoreGraphics
import Synchronization

/// Where the thing in a picture is, without the clear space around a cutout. Found once for each file while the app is open.
nonisolated enum PictureEdges {
    private static let found = Mutex<[String: CGRect]>([:])

    /// What's known already, as parts of the picture's width and height from its top left.
    static func known(_ files: [String]) -> [String: CGRect] {
        found.withLock { found in Dictionary(files.compactMap { file in found[file].map { (file, $0) } }, uniquingKeysWith: { first, _ in first }) }
    }

    /// Looks at the ones that aren't known yet, a few at a time. A picture that can't be read is left out, so it's tried again.
    @concurrent static func find(_ files: [String]) async {
        let known = known(files)
        var waiting = Set(files).subtracting(known.keys).makeIterator()
        await withTaskGroup(of: Void.self) { group in
            func next() {
                guard let file = waiting.next() else { return }
                group.addTask {
                    guard let image = await ImageCache.shared.load(file, .small) else { return }
                    let edges = of(image)
                    found.withLock { $0[file] = edges }
                }
            }
            for _ in 0..<6 { next() }
            while await group.next() != nil, !Task.isCancelled { next() }
        }
    }

    static func of(_ image: CGImage) -> CGRect {
        let whole = CGRect(x: 0, y: 0, width: 1, height: 1)
        if [.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo) { return whole }
        let (width, height) = (min(image.width, 320), min(image.height, 320))
        var alpha = [UInt8](repeating: 0, count: width * height)
        alpha.withUnsafeMutableBytes { bytes in
            CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)?
                .draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        var (left, right, top, bottom) = (width, -1, height, -1)
        for y in 0..<height {
            for x in 0..<width where alpha[y * width + x] > 25 {
                (left, right, top, bottom) = (min(left, x), max(right, x), min(top, y), max(bottom, y))
            }
        }
        guard right >= left else { return whole }
        return CGRect(x: Double(left) / Double(width), y: Double(top) / Double(height),
                      width: Double(right - left + 1) / Double(width), height: Double(bottom - top + 1) / Double(height))
    }
}
