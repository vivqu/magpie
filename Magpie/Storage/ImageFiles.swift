import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The image files, each with a small copy beside it for grids and photo rows. A photo is kept as it came, except that
/// one with a background becomes a JPEG when that's smaller.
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

    /// Puts back a file that's missing. One that's there is never replaced.
    func restore(_ data: Data, as name: String) throws -> Bool {
        guard !exists(name) else { return true }
        return try write(data, as: name, minimumSide: 1) != nil
    }

    private func write(_ data: Data, as known: String?, minimumSide: Int) throws -> String? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let typeName = CGImageSourceGetType(source) as String?, let type = UTType(typeName), type.conforms(to: .image),
              let ending = type.preferredFilenameExtension,
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int, let height = info[kCGImagePropertyPixelHeight] as? Int,
              min(width, height) >= minimumSide, width <= 20_000, height <= 20_000, width * height <= 100_000_000 else { return nil }
        // A photo that's put back keeps its name, and so its kind.
        let jpeg = known == nil && type != .jpeg ? Self.jpeg(of: source, width: width, height: height) : nil
        let isSmaller = jpeg.map { $0.count < data.count } ?? false
        let saved = isSmaller ? jpeg! : data
        guard let copy = Self.scaled(isSmaller ? CGImageSourceCreateWithData(saved as CFData, nil) ?? source : source, to: Self.smallSide) else { return nil }

        let name = known ?? "\(UUID().uuidString).\(isSmaller ? "jpeg" : ending)"
        try FileManager.default.createDirectory(at: folder.appending(path: "Small"), withIntermediateDirectories: true)
        // The small copy keeps the same name whatever its format. Readers go by its contents.
        let isOpaque = [.none, .noneSkipFirst, .noneSkipLast].contains(copy.alphaInfo)
        let format: UTType = isOpaque ? .jpeg : .png
        guard let destination = CGImageDestinationCreateWithURL(small(name) as CFURL, format.identifier as CFString, 1, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(destination, copy, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        do {
            try saved.write(to: original(name), options: .atomic)
        } catch {
            delete(name)
            throw error
        }
        return name
    }

    /// The same picture as a JPEG, with its size, colors and orientation. Nil for one that's see-through anywhere, or that moves.
    static func jpeg(of source: CGImageSource, width: Int, height: Int) -> Data? {
        guard CGImageSourceGetCount(source) == 1, let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              isOpaque(image, width: width, height: height) else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImageFromSource(destination, source, 0, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// Many photos could be see-through and aren't, so every pixel is looked at.
    private static func isOpaque(_ image: CGImage, width: Int, height: Int) -> Bool {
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
