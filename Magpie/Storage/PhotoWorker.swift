import CoreGraphics
import Foundation
import SwiftData

/// Looks at each new photo once, after it's saved. It removes a plain background, and keeps what Explore needs to know.
/// It works out what's left each time it runs, so it can be stopped at any time.
@MainActor
final class PhotoWorker {
    static let shared = PhotoWorker()

    var files = ImageFiles.shared
    var cut: @Sendable (URL) -> CGImage? = { Cutout.make(from: $0).image }
    /// Off until cutouts have been looked over on a copy of the collection.
    var makesCutouts = false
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

    private struct Found: Sendable {
        var cutout: String?
        var shape: Double
        var fit: PhotoFit
    }

    private func run(_ context: ModelContext) async {
        let photos = (try? context.fetch(FetchDescriptor<ItemImage>(predicate: #Predicate { !$0.isUnused }))) ?? []
        let (files, cut) = (files, cut)
        var unsaved = 0
        for photo in photos where !photo.isDeleted && photo.modelContext != nil {
            // Cutouts have no web address, so on a new Mac they're made again.
            let isLost = photo.cutoutFile.map { !files.exists($0) } ?? false
            guard photo.tileFit == nil || makesCutouts && !photo.cutoutChecked || isLost else { continue }
            let (file, showsOriginal) = (photo.originalFile, photo.showsOriginal)
            // Vivian's own photos stay as they are. A badge would be cut out along with the product.
            let canCut = makesCutouts && !photo.isUploaded && !photo.isGenerated && !photo.hasBadge
            guard let result = await Self.look(at: file, cutout: isLost ? nil : photo.cutoutFile, tries: canCut && (!photo.cutoutChecked || isLost),
                                               showsOriginal: showsOriginal, cut: cut, in: files) else { continue }
            // It may have been changed or deleted in the meantime.
            guard !photo.isDeleted, photo.modelContext != nil, photo.originalFile == file, !photo.isUnused else {
                if result.cutout != photo.cutoutFile { result.cutout.map(files.delete) }
                continue
            }
            (photo.cutoutFile, photo.cutoutChecked) = (result.cutout, makesCutouts || photo.cutoutChecked)
            if photo.showsOriginal == showsOriginal { (photo.shape, photo.tileFit) = (result.shape, result.fit.rawValue) }
            unsaved += 1
            // Now and then, so quitting early loses little and Explore doesn't change with every photo.
            if unsaved == 10 {
                try? context.save()
                unsaved = 0
            }
        }
        if unsaved > 0 { try? context.save() }
    }

    @concurrent private static func look(at file: String, cutout: String?, tries: Bool, showsOriginal: Bool,
                                         cut: @Sendable (URL) -> CGImage?, in files: ImageFiles) async -> Found? {
        // A photo that isn't here yet is looked at once it's been downloaded.
        guard files.exists(file) else { return nil }
        var cutout = cutout
        if tries, let image = cut(files.original(file)) { cutout = try? files.saveCutout(image, of: file) }
        guard let image = files.load(showsOriginal ? file : cutout ?? file, small: true) else { return nil }
        let shape = Double(image.width) / Double(image.height)
        let fit = cutout != nil && !showsOriginal ? .spaced : await PhotoFit.of(image, in: WallLayout.tileShape(for: shape))
        return Found(cutout: cutout, shape: shape, fit: fit)
    }
}
