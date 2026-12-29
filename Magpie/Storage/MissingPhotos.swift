import Foundation
import ImageIO
import MagpieCore
import SwiftData

/// Downloads the photos whose files aren't on this Mac, from the web addresses kept with them.
/// It works out what's missing each time it starts, so stopping loses nothing.
@MainActor @Observable
final class MissingPhotos {
    static let shared = MissingPhotos()

    struct Count: Equatable {
        /// Can be downloaded again.
        var missing = 0
        /// The user added these, so only a backup has them.
        var backupOnly = 0
    }

    private(set) var count = Count()
    private(set) var isRunning = false
    private(set) var done = 0
    private(set) var total = 0
    /// Items with a photo that couldn't be downloaded.
    private(set) var failed: [String] = []
    private var task: Task<Void, Never>?

    @ObservationIgnored var files = ImageFiles.shared
    @ObservationIgnored var pause = Duration.seconds(1)
    @ObservationIgnored var image: @Sendable (URL) async -> Data? = {
        let web = WebFetcher()
        return { await web.image($0) }
    }()

    func check(_ context: ModelContext) {
        let missing = Self.missing(in: context, files: files)
        count = Count(missing: missing.count { address(of: $0) != nil }, backupOnly: missing.count { address(of: $0) == nil })
    }

    func start(_ context: ModelContext) {
        guard !isRunning else { return }
        isRunning = true
        task = Task {
            await run(context)
            isRunning = false
            check(context)
        }
    }

    func stop() { task?.cancel() }
    func finish() async { await task?.value }

    private func run(_ context: ModelContext) async {
        let photos = Self.missing(in: context, files: files).compactMap { photo in
            address(of: photo).map { (id: photo.persistentModelID, file: photo.originalFile, item: photo.item?.name ?? "", address: $0) }
        }
        (done, total, failed) = (0, photos.count, [])
        let files = files
        for (index, photo) in photos.enumerated() {
            if index > 0 { try? await Task.sleep(for: pause) }
            guard !Task.isCancelled else { return }
            let data = await image(photo.address)
            guard !Task.isCancelled else { return }
            // The item may have been deleted while this was downloading.
            let id = photo.id
            guard (try? context.fetchCount(FetchDescriptor<ItemImage>(predicate: #Predicate { $0.persistentModelID == id }))) == 1 else { continue }
            let isSaved = await Task.detached {
                guard let data else { return false }
                return (try? files.restore(data, as: photo.file)) ?? false
            }.value
            if isSaved { ImageCache.photoArrived() } else if !failed.contains(photo.item) { failed.append(photo.item) }
            done += 1
        }
    }

    private func address(of photo: ItemImage) -> URL? { photo.sourceURL.flatMap { URL(string: $0) } }

    private static func missing(in context: ModelContext, files: ImageFiles) -> [ItemImage] {
        let photos = (try? context.fetch(FetchDescriptor<ItemImage>(sortBy: [SortDescriptor(\.order)]))) ?? []
        return photos.filter { !$0.isUnused && !files.exists($0.originalFile) }
            .sorted { ($0.item?.position ?? 0, $0.order) < ($1.item?.position ?? 0, $1.order) }
    }
}
