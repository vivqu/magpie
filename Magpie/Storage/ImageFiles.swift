import CoreGraphics
import Foundation
import ImageIO
import Synchronization
import UniformTypeIdentifiers

/// The image files, each with a small copy beside it for grids and photo rows. A photo arrives as it came. Once it's kept
/// with an item, one with a background becomes a JPEG when that's smaller.
/// The ones a sparkle has replaced are in a folder of their own, with "Originals/" in their names.
struct ImageFiles: Sendable {
    static let shared = ImageFiles(folder: Storage.folder.appending(path: "Images", directoryHint: .isDirectory))

    static let smallSide = 640
    static let fullSide = 2000

    let folder: URL

    func original(_ name: String) -> URL { folder.appending(path: name) }
    func small(_ name: String) -> URL { folder.appending(path: "Small/\(name)") }

    /// Checks that the data really is an image, then saves it. Returns the new file's name, or nil.
    func save(_ data: Data, minimumSide: Int = 1) throws -> String? { try write(data, as: nil, minimumSide: minimumSide) }

    func exists(_ name: String) -> Bool { FileManager.default.fileExists(atPath: original(name).path) }

    /// Makes the JPEG of a photo that's being kept, when it has a background and that's smaller. Returns the new file's name,
    /// or nil when the photo stays as it is. The first file is still there, for the caller to delete once the change is saved.
    func convert(_ name: String) throws -> String? {
        guard let data = try? Data(contentsOf: original(name)), let jpeg = Self.smallerJPEG(of: data) else { return nil }
        return try write(jpeg, as: "\(UUID().uuidString).jpeg", minimumSide: 1)
    }

    /// The new names of the photos that became JPEG files, by their old ones. Several are done at a time.
    func convert(_ names: [String]) -> [String: String] {
        let found = Mutex<[String: String]>([:])
        DispatchQueue.concurrentPerform(iterations: names.count) { index in
            // One that can't be converted stays as it came.
            guard let new = try? convert(names[index]) else { return }
            found.withLock { $0[names[index]] = new }
        }
        return found.withLock { $0 }
    }

    /// Puts back a file that's missing. One that's there is never replaced. It becomes a JPEG as a kept photo does,
    /// unless its name says it's another kind.
    func restore(_ data: Data, as name: String) throws -> Bool {
        guard !exists(name) else { return true }
        let isJPEG = ["", "jpeg", "jpg"].contains((name as NSString).pathExtension.lowercased())
        return try write(isJPEG ? Self.smallerJPEG(of: data) ?? data : data, as: name, minimumSide: 1) != nil
    }

    private func write(_ data: Data, as known: String?, minimumSide: Int) throws -> String? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let typeName = CGImageSourceGetType(source) as String?, let type = UTType(typeName), type.conforms(to: .image),
              let ending = type.preferredFilenameExtension,
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int, let height = info[kCGImagePropertyPixelHeight] as? Int,
              min(width, height) >= minimumSide, width <= 20_000, height <= 20_000, width * height <= 100_000_000,
              let copy = Self.scaled(source, to: Self.smallSide) else { return nil }

        let name = known ?? "\(UUID().uuidString).\(ending)"
        try FileManager.default.createDirectory(at: folder.appending(path: "Small"), withIntermediateDirectories: true)
        // The small copy keeps the same name whatever its format. Readers go by its contents.
        let isOpaque = [.none, .noneSkipFirst, .noneSkipLast].contains(copy.alphaInfo)
        let format: UTType = isOpaque ? .jpeg : .png
        guard let destination = CGImageDestinationCreateWithURL(small(name) as CFURL, format.identifier as CFString, 1, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(destination, copy, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        do {
            try data.write(to: original(name), options: .atomic)
        } catch {
            delete(name)
            throw error
        }
        return name
    }

    /// The same picture as a JPEG, with its size, colors and orientation. Nil for one that's a JPEG already, that's see-through
    /// anywhere, that moves, or that wouldn't be smaller.
    private static func smallerJPEG(of original: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(original as CFData, nil), CGImageSourceGetType(source) as String? != UTType.jpeg.identifier,
              CGImageSourceGetCount(source) == 1, let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width * image.height <= 100_000_000, isOpaque(image) else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImageFromSource(destination, source, 0, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        return CGImageDestinationFinalize(destination) && data.length < original.count ? data as Data : nil
    }

    /// Many photos could be see-through and aren't, so every pixel is looked at.
    private static func isOpaque(_ image: CGImage) -> Bool {
        let (width, height) = (image.width, image.height)
        if [.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo) { return true }
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return false }
        context.setBlendMode(.copy)
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let pixels = context.data else { return false }
        return UnsafeRawBufferPointer(start: pixels, count: context.bytesPerRow * height).allSatisfy { $0 == 255 }
    }

    /// Where a photo goes when its background is removed, beside the photos and apart from them.
    static let originals = "Originals"

    /// A second copy under a new name, so two items never share a file.
    func copy(_ name: String, toOriginals isOriginal: Bool = false) throws -> String {
        let new = (isOriginal ? Self.originals + "/" : "") + "\(UUID().uuidString).\((name as NSString).pathExtension)"
        if isOriginal {
            for file in [original(new), small(new)] {
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            }
        }
        try FileManager.default.copyItem(at: original(name), to: original(new))
        do {
            try FileManager.default.copyItem(at: small(name), to: small(new))
        } catch {
            delete(new)
            throw error
        }
        return new
    }

    /// Saves a photo without its background beside the original, which stays as it is.
    func saveCutout(_ image: CGImage, of name: String) throws -> String? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.heic.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return try write(data as Data, as: "\((name as NSString).deletingPathExtension)-cutout.heic", minimumSide: 1)
    }

    func delete(_ name: String) {
        try? FileManager.default.removeItem(at: original(name))
        try? FileManager.default.removeItem(at: small(name))
    }

    /// Width over height, read from the start of the small copy.
    func shape(_ name: String) -> Double? {
        guard let source = CGImageSourceCreateWithURL(small(name) as CFURL, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Double, let height = info[kCGImagePropertyPixelHeight] as? Double,
              width > 0, height > 0 else { return nil }
        return width / height
    }

    /// Reads an image no larger than it needs to be on screen.
    func load(_ name: String, small isSmall: Bool) -> CGImage? {
        let url = isSmall ? small(name) : original(name)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return Self.scaled(source, to: isSmall ? Self.smallSide : Self.fullSide)
    }

    private static func scaled(_ source: CGImageSource, to side: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
        ] as CFDictionary)
    }
}
