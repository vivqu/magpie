import CoreGraphics
import Foundation
import ImageIO

/// What the user has put on the first add page: a link, photos, or both. It stays while they look at other screens, and until
/// the item is saved. The photos are copies in memory, so the files they came from are never touched.
@MainActor @Observable
final class NewFind {
    struct Photo: Identifiable {
        let id = UUID()
        fileprivate(set) var data: Data
        /// No larger than the box needs.
        fileprivate(set) var image: CGImage
        /// Whether it came without a background.
        let isClear: Bool
        /// The photo with its background, when that has been removed. It's kept until the item is saved.
        fileprivate(set) var original: (data: Data, image: CGImage)?
        var shape: CGFloat { CGFloat(image.width) / CGFloat(image.height) }
    }

    var link = "" { didSet { if link != oldValue { message = "" } } }
    private(set) var photos: [Photo] = []
    /// Whether it's something the user has, which goes to Collection.
    var isOwned = false
    var message = ""
    private var loading: Task<Void, Never>?
    private var loads = 0
    /// Photos whose background is being removed.
    private var cleaning: [UUID: Task<Void, Never>] = [:]
    /// Why OpenAI's last try at a photo changed nothing, by photo, until the next try.
    private(set) var photoProblems: [UUID: PhotoCleaner.Problem] = [:]

    /// Nothing goes on while photos are still being read, so none are left behind.
    var canContinue: Bool { loads == 0 && !(hasNoLink && photos.isEmpty) }
    /// Nothing here that leaving the app would lose.
    var isEmpty: Bool { hasNoLink && photos.isEmpty && loads == 0 }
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
        stopRemovingBackground(of: photo)
        photos.removeAll { $0.id == photo.id }
        message = ""
    }

    /// The first place makes it the main photo.
    func move(_ photo: Photo, to place: Int) {
        guard let from = photos.firstIndex(where: { $0.id == photo.id }) else { return }
        photos.insert(photos.remove(at: from), at: min(max(place, 0), photos.count))
    }

    func clear() {
        cleaning.values.forEach { $0.cancel() }
        cleaning = [:]
        photoProblems = [:]
        (link, photos, message) = ("", [], "")
    }

    // MARK: Backgrounds

    var isRemovingBackgrounds: Bool { !cleaning.isEmpty }
    func isRemovingBackground(of photo: Photo) -> Bool { cleaning[photo.id] != nil }

    /// Sends one photo to OpenAI, and puts what comes back in its place.
    @discardableResult
    func removeBackground(of photo: Photo, with cleaner: PhotoCleaner = .live) -> Task<Void, Never>? {
        guard cleaning[photo.id] == nil else { return nil }
        message = ""
        photoProblems[photo.id] = nil
        let task = Task {
            let result = await cleaner.clean(photo.data)
            guard !Task.isCancelled else { return }
            var new: Photo?
            if case .success(let picture) = result { new = await Self.read([picture]).first }
            guard !Task.isCancelled else { return }
            cleaning[photo.id] = nil
            if let new, let index = photos.firstIndex(where: { $0.id == photo.id }) {
                photos[index].original = (photo.data, photo.image)
                (photos[index].data, photos[index].image) = (new.data, new.image)
                clearProgress()
            } else {
                let problem = PhotoCleaner.noted(result, for: "Remove background")
                (message, photoProblems[photo.id]) = (problem.message, problem)
            }
        }
        cleaning[photo.id] = task
        return task
    }

    func stopRemovingBackground(of photo: Photo) {
        cleaning.removeValue(forKey: photo.id)?.cancel()
        clearProgress()
    }

    /// The message from Continue goes once nothing is being removed.
    private func clearProgress() {
        if cleaning.isEmpty, message == ItemDraft.removing { message = "" }
    }

    func bringBack(_ photo: Photo) {
        guard let original = photo.original, let index = photos.firstIndex(where: { $0.id == photo.id }) else { return }
        (photos[index].data, photos[index].image, photos[index].original) = (original.data, original.image, nil)
    }

    /// Leaves out what can't be read.
    @concurrent private static func read(_ photos: [Data]) async -> [Photo] {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceThumbnailMaxPixelSize: 960] as CFDictionary
        return photos.compactMap { data in
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
            return Photo(data: data, image: image, isClear: PhotoCleaner.isClear(image))
        }
    }
}
