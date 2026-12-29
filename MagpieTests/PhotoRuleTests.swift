import AppKit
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

    @Test func onlyChosenPhotosAreKept() async throws {
        let draft = await newDraft { photos, product in
            #expect(photos.count == 3 && product.name == "Towel")
            return .success(Maggie.PhotoChoice(keep: [2, 0], badges: [2]))
        }
        #expect(letters(draft.fields.photos) == "ca" && letters(draft.fields.unused) == "b")
        let leftOut = draft.fields.unused[0].file
        #expect(draft.save())
        let item = try #require(draft.item)
        #expect(item.orderedImages.map(\.hasBadge) == [true, false] && !item.imageChosen)
        // The one left out is gone, with its file and its address.
        #expect(item.images.count == 2 && !files.exists(leftOut) && files.load(leftOut, small: true) == nil)
        #expect(ItemDraft(item, files: files).fields.unused.isEmpty)
        let missing = MissingPhotos()
        missing.files = files
        missing.check(context)
        #expect(missing.count == MissingPhotos.Count())
        #expect(await WallTile.all(in: container, files: files).map(\.photo.file) == [item.orderedImages[0].originalFile])
    }

    @Test func ownPhotosFromTheAddPageComeAfterTheShops() async throws {
        let (counter, own) = (Counter(), [samplePNG(width: 300, height: 100), samplePNG(width: 100, height: 300)])
        let draft = ItemDraft(newIn: context, link: "https://shop.example/towel", files: files)
        draft.startReading(with: reader { photos, _ in
            await counter.add()
            // Only the shop's photos are sent, once.
            #expect(photos.count == 3)
            return .success(Maggie.PhotoChoice(keep: [1]))
        }, adding: own.map { .init(data: $0) })
        await draft.finishReading()
        #expect(await counter.count == 1)
        #expect(draft.fields.photos.map(\.isUploaded).suffix(2) == [true, true] && draft.fields.photos.dropLast(2).allSatisfy { !$0.isUploaded })
        #expect(draft.fields.photos.suffix(2).map { files.shape($0.file).map { $0 > 1 } } == [true, false])
        #expect(draft.save())

        // The same link again: what's saved, then the new photos.
        let again = ItemDraft(newIn: context, link: "https://shop.example/towel", files: files)
        again.startReading(with: reader { _, _ in nil }, adding: own.map { .init(data: $0) })
        await again.finishReading()
        #expect(again.duplicate === draft.item && again.fields.photos.count == draft.fields.photos.count + 2 && again.message == "You already saved this.")
    }

    @Test func ownPhotosStayWhenTheLinkCantBeRead() async throws {
        let draft = ItemDraft(newIn: context, link: "https://shop.example/closed", files: files)
        let closed = ShopReader(page: { WebFetcher.Page(status: 403, finalURL: $0.absoluteString, html: "") }, image: { _ in nil }, rate: { _ in nil }, ask: { _ in nil }, choose: { _, _ in nil })
        draft.startReading(with: closed, adding: [.init(data: samplePNG()), .init(data: samplePNG(width: 100))])
        await draft.finishReading()
        #expect(draft.fields.photos.count == 2 && draft.isUnread && draft.message.hasPrefix("This shop’s page couldn’t be read."))
        draft.fields.name = "Towel"
        #expect(draft.save() && draft.item?.orderedImages.count == 2 && draft.item?.url == "https://shop.example/closed")
    }

    @Test func aPhotoLeftOutCanBeAddedBeforeSaving() async throws {
        // Cancelling a new item leaves no files at all.
        let cancelled = await newDraft { _, _ in .success(Maggie.PhotoChoice(keep: [0])) }
        let names = (cancelled.fields.photos + cancelled.fields.unused).map(\.file)
        cancelled.discard()
        #expect(names.count == 3 && !names.contains(where: files.exists))

        let draft = await newDraft { _, _ in .success(Maggie.PhotoChoice(keep: [2, 0])) }
        draft.use(draft.fields.unused[0])
        #expect(letters(draft.fields.photos) == "cab" && draft.fields.unused.isEmpty && draft.save())
        let item = try #require(draft.item)
        #expect(item.orderedImages.count == 3 && item.imageChosen && item.orderedImages.allSatisfy { files.exists($0.originalFile) })
    }

    @Test func removingAPhotoDeletesItOnceSaved() async throws {
        let draft = await newDraft { _, _ in .success(Maggie.PhotoChoice(keep: [0, 1])) }
        #expect(draft.save())
        let item = try #require(draft.item)
        let (first, second) = (item.orderedImages[0].originalFile, item.orderedImages[1].originalFile)

        // Cancel brings it back, with its file.
        let cancelled = ItemDraft(item, files: files)
        cancelled.remove(cancelled.fields.photos[0])
        #expect(letters(cancelled.fields.photos) == "b")
        cancelled.discard()
        #expect(item.orderedImages.map(\.originalFile) == [first, second] && files.exists(first))

        // Save deletes a shop's photo and one the user added.
        let edit = ItemDraft(item, files: files)
        let mine = try #require(await edit.add([samplePNG()]))
        edit.remove(edit.fields.photos[2])
        edit.remove(edit.fields.photos[0])
        #expect(edit.save())
        #expect(item.orderedImages.map(\.originalFile) == [second])
        for file in [first, mine] { #expect(!files.exists(file) && files.load(file, small: true) == nil) }
        let addresses = try context.fetch(FetchDescriptor<ItemImage>()).map(\.sourceURL)
        #expect(Set(addresses) == ["https://shop.example/b.png"])

        // Download missing photos has nothing to bring back.
        let missing = MissingPhotos()
        missing.files = files
        missing.image = { _ in Issue.record("Downloaded"); return nil }
        missing.start(context)
        await missing.finish()
        #expect(missing.count == MissingPhotos.Count() && missing.total == 0 && item.images.count == 1)
    }

    @Test func removingEveryPhotoLeavesNone() async throws {
        let draft = await newDraft { photos, _ in .success(Maggie.PhotoChoice(keep: Array(photos.indices))) }
        #expect(draft.save())
        let item = try #require(draft.item)
        let edit = ItemDraft(item, files: files)
        while let photo = edit.fields.photos.first { edit.remove(photo) }
        #expect(edit.save() && item.images.isEmpty)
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

    // MARK: Cutouts

    private func worker(cuts: Bool = true) -> PhotoWorker {
        let worker = PhotoWorker()
        worker.files = files
        worker.cutsNew = true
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
        ItemImage(originalFile: try #require(try files.save(solidPNG())), sourceURL: "https://shop.example/\(order).png", order: order,
                  isUploaded: isUploaded, hasBadge: hasBadge)
    }

    @Test func onlyAnUntouchedMainPhotoIsCutOut() async throws {
        let item = try itemWithPhotos([photo(0), photo(1)])
        let left = try [itemWithPhotos([photo(0), photo(1, isUploaded: true)]), itemWithPhotos([photo(0, hasBadge: true)]), itemWithPhotos([photo(0)]),
                        itemWithPhotos([ItemImage(originalFile: #require(try files.save(samplePNG())), order: 0)])]
        left[2].imageChosen = true
        await work(worker())
        let photos = item.orderedImages
        let cutout = try #require(photos[0].cutoutFile)
        #expect(photos[1].cutoutFile == nil && left.flatMap(\.images).allSatisfy { $0.cutoutFile == nil && $0.tileFit != nil })
        #expect(photos[0].shownFile == cutout && photos[0].tileFit == "spaced" && photos[0].shape == 0.6 && photos[0].nearColor?.hasPrefix("#") == true)
        // The original stays, and the new file is see-through.
        #expect(files.exists(photos[0].originalFile) && files.load(cutout, small: false)?.alphaInfo.isSeeThrough == true)
        #expect(await WallTile.all(in: container, files: files).contains { $0.photo.file == cutout && $0.photo.isCutout })

        // It's only tried once, but a cutout whose file is gone is made again.
        await work(worker(cuts: false))
        #expect(photos[0].cutoutFile == cutout)
        files.delete(cutout)
        await work(worker())
        #expect(photos[0].cutoutFile == cutout && files.exists(cutout))
    }

    @Test func newPhotosKeepTheirBackgroundUnlessItsSwitchedOn() async throws {
        #expect(!PhotoWorker().cutsNew)
        let item = try itemWithPhotos([photo(0)])
        let worker = worker()
        worker.cutsNew = false
        await work(worker)
        let photo = try #require(item.orderedImages.first)
        #expect(photo.cutoutFile == nil && photo.tileFit != nil && !photo.cutoutChecked)
    }

    @Test func aChangeMadeWhileCuttingWins() async throws {
        let item = try itemWithPhotos([photo(0), photo(1)])
        let worker = worker()
        let (started, go) = (DispatchSemaphore(value: 0), DispatchSemaphore(value: 0))
        worker.cut = { _ in
            started.signal()
            go.wait()
            return ImageFiles.sample(300, 500)
        }
        worker.start(context)
        await Task.detached { waitFor(started) }.value
        let edit = ItemDraft(item, files: files)
        edit.move(edit.fields.photos[1], to: 0)
        #expect(edit.save())
        let order = item.orderedImages.map(\.originalFile)
        go.signal()
        await worker.finish()
        #expect(item.orderedImages.map(\.originalFile) == order && item.images.allSatisfy { $0.cutoutFile == nil })
        #expect(try FileManager.default.contentsOfDirectory(atPath: files.folder.path).allSatisfy { !$0.contains("cutout") })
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

private nonisolated func waitFor(_ semaphore: DispatchSemaphore) { semaphore.wait() }

private func solidPNG() -> Data {
    let context = CGContext(data: nil, width: 900, height: 600, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.setFillColor(gray: 0.9, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 900, height: 600))
    return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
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

private actor Counter {
    private(set) var count = 0
    func add() { count += 1 }
}
