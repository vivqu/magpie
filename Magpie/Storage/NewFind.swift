import CoreGraphics
import Foundation
import ImageIO

/// What Vivian has put on the first add page: a link, photos, or both. It stays while they look at other screens, and until
/// the item is saved. The photos are copies in memory, so the files they came from are never touched.
@MainActor @Observable
final class NewFind {
    struct Photo: Identifiable {
        let id = UUID()
        let data: Data
        /// No larger than the box needs.
        let image: CGImage
        var shape: CGFloat { CGFloat(image.width) / CGFloat(image.height) }
    }

    var link = "" { didSet { if link != oldValue { message = "" } } }
    private(set) var photos: [Photo] = []
    var message = ""
    private var loading: Task<Void, Never>?
    private var loads = 0

    /// Nothing goes on while photos are still being read, so none are left behind.
    var canContinue: Bool { loads == 0 && !(hasNoLink && photos.isEmpty) }
    var hasNoLink: Bool { link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Adds photos to the end of the row, in the order they were dropped.
    @discardableResult
    func add(_ load: @escaping @MainActor () async -> [Data]) -> Task<Void, Never> {
        let earlier = loading
        loads += 1
        let task = Task {
            let data = await load()
            let read = await Self.read(data)
            await earlier?.value
            photos += read
            message = ItemDraft.unreadMessage(data.count - read.count, of: data.count)
            loads -= 1
        }
        loading = task
        return task
    }

    func remove(_ photo: Photo) {
        photos.removeAll { $0.id == photo.id }
        message = ""
    }

    /// The first place makes it the main photo.
    func move(_ photo: Photo, to place: Int) {
        guard let from = photos.firstIndex(where: { $0.id == photo.id }) else { return }
        photos.insert(photos.remove(at: from), at: min(max(place, 0), photos.count))
    }

    func clear() { (link, photos, message) = ("", [], "") }

    /// Leaves out what can't be read.
    @concurrent private static func read(_ photos: [Data]) async -> [Photo] {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceThumbnailMaxPixelSize: 960] as CFDictionary
        return photos.compactMap { data in
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
            return Photo(data: data, image: image)
        }
    }
}
