import CoreGraphics
import Foundation
import MagpieCore
import SwiftData
import Testing
@testable import Magpie

/// Which of a shop's photos are kept, and what happens to the rest.
@MainActor @Suite struct PhotoRuleTests {
    private let files: ImageFiles
    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }

    init() throws {
        files = ImageFiles(folder: FileManager.default.temporaryDirectory.appending(path: "MagpieTests-\(UUID().uuidString)"))
        container = try Storage.open(inMemory: true)
    }

    private func reader(_ choose: @escaping ShopReader.Choose) -> ShopReader {
        ShopReader(page: { url in
            WebFetcher.Page(status: 200, finalURL: url.absoluteString, html: """
                <script type="application/ld+json">{"@type":"Product","name":"Towel","image":["https://shop.example/a.png","https://shop.example/b.png","https://shop.example/c.png"]}</script>
                """)
        }, image: { _ in samplePNG() }, rate: { _ in nil }, ask: { _ in nil }, choose: choose)
    }

    private func newDraft(_ choose: @escaping ShopReader.Choose) async -> ItemDraft {
        let draft = ItemDraft(newIn: context, link: "https://shop.example/towel", files: files)
        draft.startReading(with: reader(choose))
        await draft.finishReading()
        return draft
    }

    private func letters(_ photos: [ItemDraft.Photo]) -> String { photos.compactMap { $0.source?.suffix(5).prefix(1) }.joined() }

    @Test func onlyChosenPhotosAreKeptAndTheRestCanComeBack() async throws {
        let draft = await newDraft { photos, product in
            #expect(photos.count == 3 && product.name == "Towel")
            return .success(Maggie.PhotoChoice(keep: [2, 0], badges: [2]))
        }
        #expect(letters(draft.fields.photos) == "ca" && letters(draft.fields.unused) == "b")
        #expect(draft.save())
        let item = try #require(draft.item)
        #expect(item.orderedImages.map(\.hasBadge) == [true, false] && !item.imageChosen)
        let unused = try #require(item.unusedImages.first)
        // Only a small copy of the unused one stays, and it isn't counted as missing.
        #expect(item.unusedImages.count == 1 && !files.exists(unused.originalFile) && files.load(unused.originalFile, small: true) != nil)
        let missing = MissingPhotos()
        missing.files = files
        missing.check(context)
        #expect(missing.count == MissingPhotos.Count())
        #expect(await WallTile.all(in: container, files: files).map(\.photo.file) == [item.orderedImages[0].originalFile])

        let edit = ItemDraft(item, files: files)
        await edit.use(edit.fields.unused[0], image: { _ in nil })
        #expect(edit.fields.unused.count == 1 && !edit.message.isEmpty)
        await edit.use(edit.fields.unused[0], image: { _ in samplePNG() })
        #expect(letters(edit.fields.photos) == "cab" && edit.fields.unused.isEmpty && edit.message.isEmpty)
        #expect(edit.save() && item.orderedImages.count == 3 && item.imageChosen && files.exists(unused.originalFile))
    }

    @Test func removingAPhotoDeletesItOnceSaved() async throws {
        let draft = await newDraft { _, _ in .success(Maggie.PhotoChoice(keep: [0, 1])) }
        #expect(draft.save())
        let item = try #require(draft.item)
        let (first, second, leftOut) = (item.orderedImages[0].originalFile, item.orderedImages[1].originalFile, item.unusedImages[0].originalFile)

        // Cancel brings it back, with its file.
        let cancelled = ItemDraft(item, files: files)
        cancelled.remove(cancelled.fields.photos[0])
        #expect(letters(cancelled.fields.photos) == "b" && letters(cancelled.fields.unused) == "c")
        cancelled.discard()
        #expect(item.orderedImages.map(\.originalFile) == [first, second] && files.exists(first))

        // Save deletes a shop's photo and one Vivian added, and leaves the one Maggie left out.
        let edit = ItemDraft(item, files: files)
        let mine = try #require(await edit.add([samplePNG()]))
        edit.remove(edit.fields.photos[2])
        edit.remove(edit.fields.photos[0])
        #expect(edit.save())
        #expect(item.orderedImages.map(\.originalFile) == [second] && item.unusedImages.map(\.originalFile) == [leftOut])
        for file in [first, mine] { #expect(!files.exists(file) && files.load(file, small: true) == nil) }
        let addresses = try context.fetch(FetchDescriptor<ItemImage>()).map(\.sourceURL)
        #expect(Set(addresses) == ["https://shop.example/b.png", "https://shop.example/c.png"])

        // Download missing photos has nothing to bring back.
        let missing = MissingPhotos()
        missing.files = files
        missing.image = { _ in Issue.record("Downloaded"); return nil }
        missing.start(context)
        await missing.finish()
        #expect(missing.count == MissingPhotos.Count() && missing.total == 0 && item.images.count == 2)
    }

    @Test func removingEveryPhotoLeavesNone() async throws {
        let draft = await newDraft { photos, _ in .success(Maggie.PhotoChoice(keep: Array(photos.indices))) }
        #expect(draft.save())
        let item = try #require(draft.item)
        let edit = ItemDraft(item, files: files)
        while let photo = edit.fields.photos.first { edit.remove(photo) }
        #expect(edit.save() && item.images.isEmpty && ItemDraft(item, files: files).fields.unused.isEmpty)
    }

    @Test func addedPhotosGoLastAndStayInOrder() async throws {
        let item = Item(position: 0, name: "Mug", category: "Home")
        context.insert(item)
        let first = ItemDraft(item, files: files)
        // With no photos yet, the first becomes the main one.
        let main = try #require(await first.add([samplePNG()]))
        #expect(first.fields.photos.map(\.file) == [main] && first.save())
        let edit = ItemDraft(item, files: files)
        let last = await edit.add([samplePNG(width: 300, height: 300), Data(), samplePNG(width: 500, height: 500)])
        #expect(edit.fields.photos.count == 3 && edit.fields.photos[0].file == main && edit.fields.photos[2].file == last)
        #expect(files.load(edit.fields.photos[1].file, small: false)?.width == 300 && edit.message.hasPrefix("One of"))
        #expect(edit.save() && item.orderedImages[0].originalFile == main && item.orderedImages[2].originalFile == last)
    }

    @Test func aPhotoAddedWhileThePageIsReadKeepsItsPlace() async throws {
        let choose: ShopReader.Choose = { photos, _ in .success(Maggie.PhotoChoice(keep: Array(photos.indices))) }
        let draft = ItemDraft(newIn: context, link: "https://shop.example/towel", files: files)
        await draft.add([samplePNG(width: 300, height: 300)])
        let mine = draft.fields.photos[0].file
        draft.startReading(with: reader(choose))
        await draft.finishReading()
        #expect(draft.fields.photos.first?.file == mine)
    }

    @Test func withoutClaudeTheMacDropsRepeats() async {
        // The three photos are the same picture.
        for choose: ShopReader.Choose in [{ _, _ in nil }, { _, _ in .failure(.offline) }] {
            let draft = await newDraft(choose)
            #expect(letters(draft.fields.photos) == "a" && letters(draft.fields.unused) == "bc")
        }
    }

    @Test func onePhotoIsNeverAskedAbout() async throws {
        let file = try #require(try files.save(samplePNG()))
        let chooser = PhotoChooser(files: files) { _, _ in
            Issue.record("Asked")
            return nil
        }
        let result = await chooser.pick(from: [file], of: Maggie.Product(name: "Mug", brand: "", link: nil))
        #expect(result.choice.keep == [0])
    }

    @Test func theCatalogKeepsUnusedAddresses() throws {
        let header = "id,brand,name,category,type,price_usd,original_price,original_currency,fx_rate_to_usd,fx_date,price_entered_by,url,image_url,more_image_urls,unused_image_urls,where_to_buy,found_through,found_through_url,description,notes,date_added"
        let row = "a,,Mug,Home,,,,,,,,,https://shop.example/1.png,https://shop.example/2.png,https://shop.example/3.png,,,,,,"
        try CatalogImporter.importOnce(header + "\n" + row, into: context)
        let item = try #require(try context.fetch(FetchDescriptor<Item>()).first)
        #expect(item.orderedImages.count == 2 && item.unusedImages.map(\.sourceURL) == ["https://shop.example/3.png"])
    }

    #if DEBUG
    @Test func thePassLeavesViviansPhotosAlone() throws {
        func item(_ id: String, chosen: Bool = false) throws -> Item {
            let item = Item(catalogID: id, position: 0, name: id, category: "Home")
            context.insert(item)
            for order in 0..<3 { item.images.append(ItemImage(originalFile: try #require(try files.save(samplePNG())), sourceURL: "https://shop.example/\(order).png", order: order)) }
            item.imageChosen = chosen
            return item
        }
        let (one, two, three) = (try item("one"), try item("two", chosen: true), try item("three"))
        func row(_ item: Item) -> PhotoPass.Row {
            PhotoPass.Row(id: item.name, name: item.name, outcome: "chosen", files: item.orderedImages.map(\.originalFile), shows: [], keep: [2, 0], badges: [2], dollars: 0)
        }
        var changed = row(three)
        changed.files.reverse()
        let (order, aside) = (one.orderedImages.map(\.originalFile), files.folder.appending(path: "aside"))
        let total = try PhotoPass.apply([row(one), row(two), changed], in: context, files: files, aside: aside)
        #expect(total == (1, 2, 1))
        #expect(one.orderedImages.map(\.originalFile) == [order[2], order[0]] && one.unusedImages.map(\.originalFile) == [order[1]])
        #expect(two.orderedImages.count == 3 && three.orderedImages.count == 3)
        // The file is moved, not deleted.
        #expect(!files.exists(order[1]) && FileManager.default.fileExists(atPath: aside.appending(path: order[1]).path))

        // A later run can bring one back with its file, but not once Vivian has changed the photos.
        var back = PhotoPass.Row(id: one.name, name: one.name, outcome: "chosen", files: order, shows: [], keep: [2, 0, 1], badges: [], dollars: 0, was: [2, 0])
        one.imageChosen = true
        #expect(try PhotoPass.apply([back], in: context, files: files, aside: aside) == (0, 0, 0))
        one.imageChosen = false
        #expect(try PhotoPass.apply([back], in: context, files: files, aside: aside) == (1, 3, 0))
        #expect(one.orderedImages.map(\.originalFile) == [order[2], order[0], order[1]] && files.exists(order[1]))
        back.keep = [0]
        #expect(try PhotoPass.apply([back], in: context, files: files, aside: aside) == (0, 0, 0))
    }
    #endif

    // MARK: Cutouts

    private func worker(cuts: Bool = true) -> PhotoWorker {
        let worker = PhotoWorker()
        worker.files = files
        worker.cut = { _ in cuts ? ImageFiles.sample(300, 500) : nil }
        return worker
    }

    private func work(_ worker: PhotoWorker) async {
        worker.start(context)
        await worker.finish()
    }

    private func itemWithPhotos(_ photos: [ItemImage]) throws -> Item {
        let item = Item(position: 0, name: "Lamp", category: "Home")
        context.insert(item)
        item.images = photos
        try context.save()
        return item
    }

    private func photo(_ order: Int, isUploaded: Bool = false, hasBadge: Bool = false) throws -> ItemImage {
        ItemImage(originalFile: try #require(try files.save(samplePNG())), sourceURL: "https://shop.example/\(order).png", order: order,
                  isUploaded: isUploaded, hasBadge: hasBadge)
    }

    @Test func onlyShopPhotosWithoutABadgeAreCutOut() async throws {
        let item = try itemWithPhotos([photo(0), photo(1, isUploaded: true), photo(2, hasBadge: true)])
        await work(worker())
        let photos = item.orderedImages
        let cutout = try #require(photos[0].cutoutFile)
        #expect(photos.map { $0.cutoutFile != nil } == [true, false, false] && photos.allSatisfy(\.cutoutChecked))
        #expect(photos[0].shownFile == cutout && photos[0].tileFit == "spaced" && photos[0].shape == 0.6)
        // The original stays, and the new file is see-through.
        #expect(files.exists(photos[0].originalFile) && files.load(cutout, small: false)?.alphaInfo.isSeeThrough == true)
        #expect(await WallTile.all(in: container, files: files).first?.photo.file == cutout)

        // It's only tried once, but a cutout whose file is gone is made again.
        await work(worker(cuts: false))
        #expect(photos[0].cutoutFile == cutout)
        files.delete(cutout)
        await work(worker())
        #expect(photos[0].cutoutFile == cutout && files.exists(cutout))
    }

    @Test func theOriginalCanBeUsedInstead() async throws {
        let item = try itemWithPhotos([photo(0), photo(1)])
        await work(worker())
        let (original, cutout) = (item.orderedImages[0].originalFile, try #require(item.orderedImages[0].cutoutFile))
        let edit = ItemDraft(item, files: files)
        #expect(edit.fields.photos[0].shown == cutout)
        edit.toggleOriginal(edit.fields.photos[0])
        #expect(edit.fields.photos[0].shown == original && edit.save())
        #expect(item.orderedImages[0].shownFile == original && files.exists(cutout))
        await work(worker())
        #expect(item.orderedImages[0].shape == 640.0 / 427 && item.orderedImages[0].cutoutFile == cutout)

        let again = ItemDraft(item, files: files)
        again.toggleOriginal(again.fields.photos[0])
        #expect(again.save() && item.orderedImages[0].shownFile == cutout)

        // Deleting a photo deletes its cutout.
        let last = ItemDraft(item, files: files)
        last.remove(last.fields.photos[0])
        #expect(files.exists(cutout) && last.save())
        #expect(!files.exists(cutout) && !files.exists(original) && files.load(cutout, small: true) == nil && item.images.count == 1)
    }

    @Test func aPhotoWithNothingInItIsLeftAlone() throws {
        let file = try #require(try files.save(samplePNG()))
        #expect(Cutout.make(from: files.original(file)).image == nil)
    }
}

private extension ImageFiles {
    /// A see-through picture with something in the middle.
    nonisolated static func sample(_ width: Int, _ height: Int) -> CGImage? {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.fillEllipse(in: CGRect(x: 20, y: 20, width: width - 40, height: height - 40))
        return context?.makeImage()
    }
}

private extension CGImageAlphaInfo {
    var isSeeThrough: Bool { ![.none, .noneSkipFirst, .noneSkipLast].contains(self) }
}
