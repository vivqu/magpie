import CoreGraphics
import Foundation
import ImageIO
import MagpieCore
import os
import UniformTypeIdentifiers

/// Takes a photo's background away with OpenAI, or has it make a cover photo. It's only ever started by a click.
struct PhotoCleaner: Sendable {
    typealias Problem = BackgroundRemover.Problem

    var clean: @Sendable (Data) async -> Result<Data, Problem>
    /// Makes one flat photo of the product in all of these.
    var cover: @Sendable ([Data], BackgroundRemover.Product) async -> Result<Data, Problem> = { _, _ in .failure(.failed) }

    /// The key is read from the Keychain for each photo and never kept. Tests never get through to OpenAI.
    static let live = PhotoCleaner { photo in
        await clean(photo) { png, size in await withKey { await remover.remove(from: png, size: size, key: $0) } }
    } cover: { photos, product in
        await cover(from: photos) { pngs in await withKey { await remover.cover(from: pngs, of: product, key: $0) } }
    }

    private static func withKey(_ ask: (String) async -> (Result<Data, Problem>, ImageUsage)) async -> Result<Data, Problem> {
        guard !Startup.isTesting else { return .failure(.failed) }
        guard let key = try? KeychainStore.openAIKey.read(), !key.isEmpty else { return .failure(.noKey) }
        let (result, usage) = await ask(key)
        await MainActor.run { try? UsageLog.images.add(usage) }
        return result
    }

    /// Why nothing came of it, also written to the Mac's log. Only the kind of problem goes there, nothing about the item.
    static func noted(_ result: Result<Data, Problem>, for action: String) -> Problem {
        // A picture that came back but couldn't be saved counts as failed.
        let problem = if case .failure(let problem) = result { problem } else { Problem.failed }
        log.notice("\(action, privacy: .public) changed nothing: \(String(describing: problem), privacy: .public)")
        return problem
    }

    private static let log = Logger(subsystem: "com.vivqu.Magpie", category: "OpenAI")

    private static let remover = BackgroundRemover()

    static var hasKey: Bool { !Startup.isTesting && (try? KeychainStore.openAIKey.exists()) == true }

    /// Prepares the photo, waits for its turn, and looks at what comes back.
    static func clean(_ photo: Data, turns: Turns = .shared, ask: @Sendable (Data, BackgroundRemover.Size) async -> Result<Data, Problem>) async -> Result<Data, Problem> {
        guard let (png, size) = await prepare(photo) else { return .failure(.failed) }
        guard await turns.take() else { return .failure(.failed) }
        let result = await ask(png, size)
        await turns.giveBack()
        guard case .success(let picture) = result else { return result }
        return await finish(picture, of: photo).map { .success($0) } ?? .failure(.unclean)
    }

    /// The same for a cover photo. It keeps the whole frame that comes back.
    static func cover(from photos: [Data], ask: @Sendable ([Data]) async -> Result<Data, Problem>) async -> Result<Data, Problem> {
        var pngs: [Data] = []
        for photo in photos {
            guard pngs.count < BackgroundRemover.maximumPhotos, !Task.isCancelled else { break }
            if let png = await reference(photo) { pngs.append(png) }
        }
        guard !pngs.isEmpty, await Turns.shared.take() else { return .failure(.failed) }
        let result = await ask(pngs)
        await Turns.shared.giveBack()
        guard case .success(let picture) = result else { return result }
        return await finish(picture, of: picture).map { .success($0) } ?? .failure(.unclean)
    }

    /// At most three are with OpenAI at once. The rest wait.
    @MainActor final class Turns {
        nonisolated static let shared = Turns()
        private var taken = 0
        nonisolated init() {}

        /// False when it was cancelled while waiting.
        func take() async -> Bool {
            while taken >= 3 { guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return false } }
            guard !Task.isCancelled else { return false }
            taken += 1
            return true
        }

        func giveBack() { taken -= 1 }
    }

    // MARK: Pictures

    /// Where a photo sits in a canvas of another shape: whole, and in the middle.
    private static func place(_ width: Int, _ height: Int, in size: CGSize) -> CGRect {
        let scale = min(size.width / Double(width), size.height / Double(height))
        let (width, height) = (Double(width) * scale, Double(height) * scale)
        return CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height)
    }

    /// The photo drawn again at the size OpenAI takes. Only its pixels go along, so nothing about where or when it was taken.
    @concurrent static func prepare(_ photo: Data) async -> (Data, BackgroundRemover.Size)? {
        guard let image = read(photo, side: 3840) else { return nil }
        let size = BackgroundRemover.size(width: image.width, height: image.height)
        return redrawn(image, size.width, size.height).map { ($0, size) }
    }

    /// A photo to make a cover from, in its own shape. This is large enough to see the material.
    @concurrent static func reference(_ photo: Data) async -> Data? {
        read(photo, side: 1024).flatMap { redrawn($0, $0.width, $0.height) }
    }

    private static func redrawn(_ image: CGImage, _ width: Int, _ height: Int) -> Data? {
        guard let context = canvas(width, height) else { return nil }
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(image, in: place(image.width, image.height, in: CGSize(width: width, height: height)))
        return context.makeImage().flatMap(png)
    }

    /// What came back, in the photo's own frame, so the item keeps the margins it had. Only what `prepare` added to reach
    /// a size OpenAI takes is cut off again. Nil when the background is still there, or nothing else is.
    @concurrent static func finish(_ picture: Data, of photo: Data) async -> Data? {
        guard let image = read(picture, side: 3840), let share = shares(of: image), share.clear > 0.01, share.solid > 0.005,
              let whole = canvas(image.width, image.height), let before = read(photo, side: 3840) else { return nil }
        let (width, height) = (image.width, image.height)
        whole.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = whole.data else { return nil }
        let bytes = UnsafeRawBufferPointer(start: data, count: whole.bytesPerRow * height)
        var (left, right, top, bottom) = (width, -1, height, -1)
        for y in 0..<height {
            for x in 0..<width where bytes[y * whole.bytesPerRow + x * 4 + 3] > 25 {
                (left, right, top, bottom) = (min(left, x), max(right, x), min(top, y), max(bottom, y))
            }
        }
        guard right > left, bottom > top else { return nil }
        let item = CGRect(x: left, y: height - 1 - bottom, width: right - left + 1, height: bottom - top + 1)
        let frame = place(before.width, before.height, in: CGSize(width: width, height: height))
        guard let result = canvas(Int(frame.width.rounded()), Int(frame.height.rounded())) else { return nil }
        // Nothing faint is kept outside the item.
        result.clip(to: item.offsetBy(dx: -frame.minX, dy: -frame.minY))
        result.draw(image, in: CGRect(x: -frame.minX, y: -frame.minY, width: Double(width), height: Double(height)))
        return result.makeImage().flatMap(png)
    }

    /// True when a photo has no background already: a good part of its border is see-through. A close
    /// cutout can touch every edge, and a photo with a background has none of it see-through.
    nonisolated static func isClear(_ image: CGImage) -> Bool {
        guard ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo) else { return false }
        let scale = 96 / Double(max(image.width, image.height))
        let (width, height) = (max(Int(Double(image.width) * scale), 3), max(Int(Double(image.height) * scale), 3))
        guard let context = canvas(width, height) else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return false }
        let bytes = UnsafeRawBufferPointer(start: data, count: context.bytesPerRow * height)
        var (clear, all) = (0, 0)
        for y in 0..<height {
            for x in 0..<width where x == 0 || y == 0 || x == width - 1 || y == height - 1 {
                all += 1
                if bytes[y * context.bytesPerRow + x * 4 + 3] < 20 { clear += 1 }
            }
        }
        return clear * 4 > all
    }

    /// Whether each photo has been seen to have no background, by file. A file's picture never changes.
    @MainActor private static var known: [String: Bool] = [:]

    @MainActor static func knownClear(_ file: String) -> Bool? { known[file] }

    /// Looks once, away from the main thread. Nil when there's no picture yet.
    @MainActor static func isClear(file: String) async -> Bool? {
        if let answer = known[file] { return answer }
        var image = ImageCache.shared.cached(file, .small)
        if image == nil { image = await ImageCache.shared.load(file, .small) }
        guard let image else { return nil }
        let answer = await Task.detached { isClear(image) }.value
        known[file] = answer
        return answer
    }

    /// How much of a picture is see-through, and how much is solid.
    private static func shares(of image: CGImage) -> (clear: Double, solid: Double)? {
        let side = 128
        guard let context = canvas(side, side) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = context.data else { return nil }
        let bytes = UnsafeRawBufferPointer(start: data, count: context.bytesPerRow * side)
        var (clear, solid) = (0, 0)
        for y in 0..<side {
            for x in 0..<side {
                let alpha = bytes[y * context.bytesPerRow + x * 4 + 3]
                if alpha < 20 { clear += 1 } else if alpha > 230 { solid += 1 }
            }
        }
        return (Double(clear) / Double(side * side), Double(solid) / Double(side * side))
    }

    private static func canvas(_ width: Int, _ height: Int) -> CGContext? {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.interpolationQuality = .high
        return context
    }

    /// Turned the right way up, and no longer than `side`.
    private static func read(_ data: Data, side: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
        ] as CFDictionary)
    }

    private static func png(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
