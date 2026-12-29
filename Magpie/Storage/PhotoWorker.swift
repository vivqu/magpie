import CoreGraphics
import Foundation
import SwiftData

/// Looks at each new photo once, after it's saved, and keeps what Explore needs to know.
/// It can also remove a plain background from an item's main photo. That's off, because photos are cleaned up by hand.
/// It works out what's left each time it runs, so it can be stopped at any time.
@MainActor
final class PhotoWorker {
    static let shared = PhotoWorker()

    var files = ImageFiles.shared
    /// `defaults write com.vivqu.Magpie CutsOutNewPhotos -bool YES` switches it on. A cutout that's already there is made again either way if its file is lost.
    static let cutsNewKey = "CutsOutNewPhotos"
    var cutsNew = UserDefaults.standard.bool(forKey: cutsNewKey)
    var cut: @Sendable (URL) -> CGImage? = { Cutout.make(from: $0).image }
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
        var near: String
    }

    private func run(_ context: ModelContext) async {
        let photos = (try? context.fetch(FetchDescriptor<ItemImage>(predicate: #Predicate { !$0.isUnused }))) ?? []
        let (files, cut) = (files, cut)
        var unsaved = 0
        for photo in photos where !photo.isDeleted && photo.modelContext != nil {
            // Cutouts have no web address, so on a new Mac they're made again.
            let isLost = photo.cutoutFile.map { !files.exists($0) } ?? false
            let cuts = (cutsNew && !photo.cutoutChecked || isLost) && canCut(photo)
            guard photo.tileFit == nil || !hasColor(photo) || cuts else { continue }
            let (file, showsOriginal) = (photo.originalFile, photo.showsOriginal)
            guard let result = await Self.look(at: file, cutout: isLost ? nil : photo.cutoutFile, showsOriginal: showsOriginal, cut: cuts ? cut : nil, in: files)
            else { continue }
            // The user may have changed the item in the meantime.
            let isMissing = photo.isDeleted || photo.modelContext == nil || photo.originalFile != file
            if isMissing || cuts && !canCut(photo) {
                if result.cutout != nil, isMissing || result.cutout != photo.cutoutFile { result.cutout.map(files.delete) }
                continue
            }
            if cuts { photo.cutoutChecked = true }
            photo.cutoutFile = result.cutout
            if photo.showsOriginal == showsOriginal { (photo.shape, photo.tileFit, photo.nearColor) = (result.shape, result.fit.rawValue, result.near) }
            unsaved += 1
            // Now and then, so quitting early loses little and Explore doesn't change with every photo.
            if unsaved == 10 {
                try? context.save()
                unsaved = 0
            }
        }
        if unsaved > 0 { try? context.save() }
    }

    /// Only a cutout has a color of its own to keep.
    private func hasColor(_ photo: ItemImage) -> Bool {
        photo.tileFit == PhotoFit.spaced.rawValue ? photo.nearColor.flatMap { ProductColor($0) } != nil : photo.nearColor != nil
    }

    /// Only an item's main photo is cut out, and only while the photos are as the shop had them.
    /// A badge would be cut out along with the product.
    private func canCut(_ photo: ItemImage) -> Bool {
        guard !photo.isDeleted, photo.modelContext != nil, let item = photo.item, !item.imageChosen, !photo.isGenerated, !photo.hasBadge else { return false }
        return !item.images.contains(where: \.isUploaded) && item.orderedImages.first === photo
    }

    @concurrent private static func look(at file: String, cutout: String?, showsOriginal: Bool, cut: (@Sendable (URL) -> CGImage?)?,
                                         in files: ImageFiles) async -> Found? {
        // A photo that isn't here yet is looked at once it's been downloaded.
        guard files.exists(file) else { return nil }
        var cutout = cutout
        // One without a background is already a cutout.
        if let cut, let original = files.load(file, small: true), PhotoFit.plain(original, in: 1) != .spaced, let image = cut(files.original(file)) {
            cutout = try? files.saveCutout(image, of: file)
        }
        guard let image = files.load(showsOriginal ? file : cutout ?? file, small: true) else { return nil }
        let shape = Double(image.width) / Double(image.height)
        let fit = cutout != nil && !showsOriginal ? .spaced : await PhotoFit.of(image, in: WallLayout.tileShape(for: shape))
        return Found(cutout: cutout, shape: shape, fit: fit, near: fit == .spaced ? ProductColor(of: image).text : "none")
    }

    #if DEBUG
    static func leaveAlone(_ ids: Set<String>, in context: ModelContext) throws -> Int {
        let photos = try context.fetch(FetchDescriptor<Item>()).filter { ids.contains($0.catalogID ?? "") }.compactMap(\.orderedImages.first)
        photos.forEach { $0.cutoutChecked = true }
        try context.save()
        return photos.count
    }
    #endif
}
