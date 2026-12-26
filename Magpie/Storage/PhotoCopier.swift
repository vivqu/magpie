import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Puts a full-size photo on the clipboard, both as a picture and as a file, so it pastes into apps, browsers and Finder.
@MainActor
struct PhotoCopier {
    static let shared = PhotoCopier()

    var files = ImageFiles.shared
    var pasteboard = NSPasteboard.general
    /// Finder pastes a file, so the copy waits here under the item's name until the next one.
    var folder = URL.cachesDirectory.appending(path: "com.vivqu.Magpie/Copied photo", directoryHint: .isDirectory)

    private struct Copy: Sendable {
        let file: URL
        let png: Data
        /// The photo exactly as it was saved, when it's a JPEG.
        let jpeg: Data?
    }

    @discardableResult
    func copy(_ file: String, name: String) async -> Bool {
        let (original, folder) = (files.original(file), folder)
        guard let copy = try? await Self.prepare(original, name: name, in: folder) else { return false }
        let item = NSPasteboardItem()
        item.setString(copy.file.absoluteString, forType: .fileURL)
        item.setData(copy.png, forType: .png)
        if let jpeg = copy.jpeg { item.setData(jpeg, forType: NSPasteboard.PasteboardType(UTType.jpeg.identifier)) }
        pasteboard.clearContents()
        guard pasteboard.writeObjects([item]) else { return false }
        // Only now is the last copied file no longer needed.
        for old in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        where old.lastPathComponent != copy.file.deletingLastPathComponent().lastPathComponent {
            try? FileManager.default.removeItem(at: old)
        }
        return true
    }

    /// JPEG and PNG files stay as they are. Other kinds become PNG, because many apps and websites can't read them.
    @concurrent private static func prepare(_ original: URL, name: String, in folder: URL) async throws -> Copy {
        let data = try Data(contentsOf: original)
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = (CGImageSourceGetType(source) as String?).flatMap({ UTType($0) }),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int, let height = info[kCGImagePropertyPixelHeight] as? Int
        else { throw CocoaError(.fileReadCorruptFile) }

        var png = data
        if type != .png {
            // Read this way, a photo taken sideways is turned upright.
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: max(width, height),
            ] as CFDictionary) else { throw CocoaError(.fileReadCorruptFile) }
            let output = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil)
            else { throw CocoaError(.fileWriteUnknown) }
            CGImageDestinationAddImage(destination, image, nil)
            guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
            png = output as Data
        }

        // A folder of its own, so the name can be used as it is.
        let place = folder.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        let safe = String(name.map { "/:\\\n".contains($0) ? "-" : $0 }.prefix(80)).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        let file = place.appending(path: "\(safe.isEmpty ? "Photo" : safe).\(type == .jpeg ? "jpg" : "png")")
        try (type == .jpeg ? data : png).write(to: file)
        return Copy(file: file, png: png, jpeg: type == .jpeg ? data : nil)
    }
}

extension View {
    /// The menu for a photo. Copying isn't there while only a placeholder is showing.
    func photoMenu(_ file: String?, name: String) -> some View {
        photoMenu(file, name: name) { EmptyView() }
    }

    func photoMenu(_ file: String?, name: String, @ViewBuilder more: () -> some View) -> some View {
        modifier(PhotoMenu(file: file, name: name, more: more()))
    }
}

private struct PhotoMenu<More: View>: ViewModifier {
    let file: String?
    let name: String
    let more: More

    func body(content: Content) -> some View {
        // Looked at again when a missing photo arrives.
        let _ = ImageCache.arrivals.count
        content.contextMenu {
            if let file, ImageFiles.shared.exists(file) {
                Button("Copy Photo") { Task { await PhotoCopier.shared.copy(file, name: name) } }
            }
            more
        }
    }
}
