import CoreGraphics
import Foundation
import SwiftData

/// Looks at each new photo once, after it's saved, and keeps what Explore needs to know.
/// It works out what's left each time it runs, so stopping loses nothing.
@MainActor
final class PhotoWorker {
    static let shared = PhotoWorker()

    var files = ImageFiles.shared
    private var task: Task<Void, Never>?
    private var isWanted = false

    /// Does nothing when every photo has been looked at.
    func start(_ context: ModelContext) {
        isWanted = true
        guard task == nil else { return }
        task = Task {
            while isWanted {
                isWanted = false
                await run(context)
            }
            task = nil
        }
    }

    func finish() async { await task?.value }

    private func run(_ context: ModelContext) async {
        let photos = (try? context.fetch(FetchDescriptor<ItemImage>(predicate: #Predicate { $0.tileFit == nil && !$0.isUnused }))) ?? []
        let files = files
        var found: [(photo: ItemImage, file: String, shape: Double, fit: PhotoFit)] = []
        for photo in photos {
            let file = photo.originalFile
            guard let (shape, fit) = await Self.look(at: file, in: files) else { continue }
            found.append((photo, file, shape, fit))
        }
        var changed = false
        for (photo, file, shape, fit) in found where !photo.isDeleted && photo.modelContext != nil && photo.originalFile == file {
            (photo.shape, photo.tileFit) = (shape, fit.rawValue)
            changed = true
        }
        if changed { try? context.save() }
    }

    @concurrent private static func look(at file: String, in files: ImageFiles) async -> (Double, PhotoFit)? {
        // A photo that isn't here yet is looked at once it's been downloaded.
        guard let image = files.load(file, small: true) else { return nil }
        let shape = Double(image.width) / Double(image.height)
        return (shape, await PhotoFit.of(image, in: WallLayout.tileShape(for: shape)))
    }
}
