import SwiftUI
import AppKit
import MagpieCore
import SwiftData
import Testing
@testable import Magpie

/// A folder of its own for each test, removed afterwards.
final class TemporaryFolder {
    let url = FileManager.default.temporaryDirectory.appending(path: "MagpieTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    /// Items stop working once their container is gone, so it has to last as long as the test.
    var containers: [ModelContainer] = []
    init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }
}

/// 104 made-up items, for tests that need a collection of a real size. Does nothing when there's one already.
@MainActor func importSample(into context: ModelContext) throws {
    guard try context.fetchCount(FetchDescriptor<Item>()) == 0 else { return }
    let result = try sampleCollection()
    #expect(result.failures.isEmpty)
    try CollectionFile.add(result.items, to: context)
}

func sampleCollection() throws -> CatalogResult {
    let file = try #require(Bundle(for: TemporaryFolder.self).url(forResource: "sample-collection", withExtension: "csv"))
    return Catalog.parse(try String(contentsOf: file, encoding: .utf8))
}

/// The sample's items, with no trace of their photos.
@MainActor func importWithoutPhotos(into context: ModelContext) throws {
    guard try context.fetchCount(FetchDescriptor<Item>()) == 0 else { return }
    try importSample(into: context)
    try context.fetch(FetchDescriptor<ItemImage>()).forEach(context.delete)
    try context.save()
}

func samplePNG(width: Int = 900, height: Int = 600) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
                                  hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    return bitmap.representation(using: .png, properties: [:])!
}

/// An empty collection for a screen in a hidden window. A screen can hear about a save in another test after its own test
/// is over, and it crashes if its collection is gone by then. So these last until the tests end.
@MainActor func collectionForScreen() throws -> ModelContainer {
    let container = try Storage.open(inMemory: true)
    Kept.containers.append(container)
    return container
}

@MainActor private enum Kept { static var containers: [ModelContainer] = [] }

@MainActor @Suite struct EditingTests {
    let folder: TemporaryFolder
    var files: ImageFiles { ImageFiles(folder: folder.url.appending(path: "Images")) }

    init() throws { folder = try TemporaryFolder() }

    private func items(_ container: ModelContainer) throws -> [Item] {
        try container.mainContext.fetch(FetchDescriptor<Item>(sortBy: [SortDescriptor(\.position)]))
    }

    private func open() throws -> ModelContainer {
        let container = try Storage.open(in: folder.url)
        try importWithoutPhotos(into: container.mainContext)
        folder.containers.append(container)
        return container
    }

    @Test func everyFieldSurvivesARelaunch() async throws {
        do {
            let container = try open()
            let draft = ItemDraft(try items(container)[2], files: files)
            #expect(!draft.hasChanges)
            draft.fields.name = " New name "
            draft.fields.brand = "New brand"
            draft.fields.buyIn = .europe
            draft.fields.category = "Shoes"
            draft.fields.type = "Clogs"
            draft.fields.url = "example.com/clogs"
            draft.fields.recommendedBy = "Maya"
            draft.fields.recommendedByURL = "https://example.com/post"
            draft.fields.details = "Wooden"
            draft.fields.notes = "Try them on"
            draft.startEditingPrice()
            draft.priceText = "40"
            await draft.add([samplePNG()])
            #expect(draft.hasChanges)
            // Save keeps a price that's still being typed.
            #expect(draft.save())
        }
        folder.containers = []
        let reopened = try items(open())
        let item = reopened[2]
        #expect(reopened.count == 104)
        #expect(item.name == "New name" && item.brand == "New brand" && item.buyIn == .europe)
        #expect(item.category == "Shoes" && item.type == "Clogs" && item.url == "https://example.com/clogs")
        #expect(item.recommendedBy == "Maya" && item.recommendedByURL == "https://example.com/post")
        #expect(item.details == "Wooden" && item.notes == "Try them on")
        #expect(item.price?.details.originalAmount == 40 && item.price?.details.originalCurrency == "GBP")
        #expect(item.price?.usd == Decimal(string: "51.10"))
        #expect(item.price?.isEnteredByHand == true)
        #expect(item.images.count == 1 && item.images[0].isUploaded && item.imageChosen)
        #expect(files.load(item.images[0].originalFile, small: true)?.width == 640)
    }

    @Test func buyingMovesAnItemToCollectionAndBackKeepsWhatWasFilledIn() async throws {
        let container = try open()
        let item = try #require(try items(container).first { $0.price != nil })
        let shop = try #require(try files.save(samplePNG()))
        item.images = [ItemImage(originalFile: shop, sourceURL: "https://shop.example/a.jpg", order: 0)]
        try container.mainContext.save()
        let price = try #require(item.price?.details)
        let isByHand = item.price?.isEnteredByHand

        let bought = ItemDraft(item, files: files)
        #expect(bought.hasSavedPrice)
        await bought.addFirst([samplePNG(width: 300), samplePNG(width: 400)])
        let cut = ItemDraft.Photo(file: "cut.png", isUploaded: true, earlier: [ItemDraft.Photo(file: shop)])
        #expect(!cut.isOwn && !ItemDraft.Photo(file: "cover.png", isUploaded: true, isCover: true).isOwn)
        #expect(bought.fields.photos.map(\.isOwn) == [true, true, false] && bought.fields.photos.last?.file == shop)
        bought.fields.size = " 7 "
        bought.fields.dateBought = BoughtDay.stored(.now)
        #expect(!item.isOwned && item.size.isEmpty)
        #expect(bought.move(toCollection: true) && bought.hasMoved)
        #expect(item.isOwned && item.size == "7" && item.dateBought == bought.fields.dateBought && item.orderedImages.count == 3)
        // A price that wasn't touched is the same one as before.
        #expect(item.price?.details == price && item.price?.isEnteredByHand == isByHand)

        let back = ItemDraft(item, files: files)
        #expect(back.move(toCollection: false) && back.hasMoved)
        #expect(!item.isOwned && item.size == "7" && item.dateBought == bought.fields.dateBought)

        // An ordinary save stays where it was, and a save that can't go ahead moves nothing.
        let edit = ItemDraft(item, files: files)
        edit.fields.notes = "warm"
        #expect(edit.save() && !edit.hasMoved)
        let unnamed = ItemDraft(item, files: files)
        unnamed.fields.name = ""
        #expect(!unnamed.move(toCollection: true) && !unnamed.fields.isOwned && !item.isOwned)
    }

    @Test(arguments: ["Pacific/Honolulu", "UTC", "Europe/London", "Asia/Seoul", "Pacific/Auckland"]) func theDayBoughtIsTheSameEverywhere(zone: String) throws {
        let zone = try #require(TimeZone(identifier: zone))
        let day = try Date("2027-01-01", strategy: .iso8601.year().month().day())
        var local = Calendar(identifier: .gregorian)
        local.timeZone = zone
        for hour in [0, 12, 23] {
            let picked = try #require(local.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: hour)))
            #expect(BoughtDay.stored(picked, in: zone) == day)
        }
        #expect(local.dateComponents([.year, .month, .day], from: BoughtDay.shown(day, in: zone)) == DateComponents(year: 2027, month: 1, day: 1))
        #expect(BoughtDay.text(day) == "1 January 2027")
    }

    @Test func problemsStopTheSave() throws {
        let item = try items(open())[0]
        let draft = ItemDraft(item, files: files)
        draft.fields.name = "  "
        #expect(!draft.save() && !draft.message.isEmpty)
        draft.fields.name = "Fine"
        draft.fields.url = "not a link"
        #expect(!draft.save())
        draft.fields.url = ""
        draft.startEditingPrice()
        draft.priceText = "lots"
        #expect(!draft.save())
        #expect(item.name == "Sample hair 1" && item.url != nil)
        draft.priceText = ""
        #expect(draft.save())
        #expect(item.price == nil && item.url == nil)
    }

    @Test func aNewCurrencyWaitsForConversion() throws {
        let item = try items(open())[0]
        let draft = ItemDraft(item, files: files)
        draft.startEditingPrice()
        draft.priceCurrency = "EUR"
        draft.priceText = "33,50"
        #expect(draft.save())
        #expect(item.price?.usd == nil)
        #expect(item.price.map { Prices.main($0.details) } == "€33.50")
    }

    @Test func choosingRemovingAndCancelling() async throws {
        let item = try items(open())[0]
        let first = ItemDraft(item, files: files)
        await first.add([samplePNG()])
        await first.add([samplePNG()])
        #expect(first.save())
        let (main, other) = (item.orderedImages[0].originalFile, item.orderedImages[1].originalFile)

        let second = ItemDraft(item, files: files)
        second.move(second.fields.photos[1], to: 0)
        #expect(second.save())
        #expect(item.orderedImages.map(\.originalFile) == [other, main])

        let cancelled = ItemDraft(item, files: files)
        await cancelled.add([samplePNG()])
        let upload = try #require(cancelled.fields.photos.last?.file)
        #expect(FileManager.default.fileExists(atPath: files.original(upload).path))
        cancelled.discard()
        #expect(!FileManager.default.fileExists(atPath: files.original(upload).path))

        let third = ItemDraft(item, files: files)
        third.remove(third.fields.photos[0])
        #expect(third.save())
        #expect(item.orderedImages.map(\.originalFile) == [main])
        #expect(!FileManager.default.fileExists(atPath: files.original(other).path))
        #expect(FileManager.default.fileExists(atPath: files.small(main).path))
    }

    /// Three photos called a, b and c, in that order.
    private func threePhotos() async throws -> (item: Item, names: [String: String]) {
        let item = try items(open())[0]
        let draft = ItemDraft(item, files: files)
        for _ in 0..<3 { await draft.add([samplePNG()]) }
        #expect(draft.save() && item.imageChosen)
        return (item, Dictionary(uniqueKeysWithValues: zip(item.orderedImages.map(\.originalFile), ["a", "b", "c"])))
    }

    @Test func photosMoveAndTheFirstIsMain() async throws {
        let (item, names) = try await threePhotos()
        let draft = ItemDraft(item, files: files)
        func row() -> String { draft.fields.photos.compactMap { names[$0.file] }.joined() }
        #expect(row() == "abc" && !draft.hasChanges)
        let undo = UndoManager()
        undo.groupsByEvent = false
        func step(_ change: () -> Void) {
            undo.beginUndoGrouping()
            change()
            undo.endUndoGrouping()
        }
        step { draft.move(draft.fields.photos[2], to: 0, undo: undo) }
        #expect(row() == "cab" && draft.hasChanges)
        step { draft.remove(draft.fields.photos[0], undo: undo) }
        #expect(row() == "ab")
        step { draft.move(draft.fields.photos[0], to: 9, undo: undo) }
        #expect(row() == "ba")
        undo.undo()
        #expect(row() == "ab")
        undo.undo()
        #expect(row() == "cab")
        undo.redo()
        #expect(row() == "ab")
        undo.undo()
        undo.undo()
        #expect(row() == "abc" && !draft.hasChanges)

        step { draft.move(draft.fields.photos[1], to: 0, undo: undo) }
        #expect(draft.save() && !undo.canUndo)
        #expect(item.orderedImages.compactMap { names[$0.originalFile] } == ["b", "a", "c"])
        #expect(ItemDraft(item, files: files).fields.photos.first?.file == item.orderedImages[0].originalFile)
    }

    @Test func cancelBringsPhotosAndTheirOrderBack() async throws {
        let (item, names) = try await threePhotos()
        let draft = ItemDraft(item, files: files)
        draft.remove(draft.fields.photos[0])
        draft.move(draft.fields.photos[1], to: 0)
        draft.discard()
        #expect(item.orderedImages.compactMap { names[$0.originalFile] } == ["a", "b", "c"])
        #expect(item.orderedImages.allSatisfy { files.exists($0.originalFile) })
    }

    @Test func placesInTheRow() {
        let row = PhotoPlaces(width: 560)
        #expect(row.columns == 7 && row.height(7) == 68 && row.height(8) == 148)
        #expect(row.origin(0) == .zero && row.origin(8) == CGPoint(x: 80, y: 80))
        #expect(row.nearest(to: CGPoint(x: 45, y: 5), count: 3) == 1 && row.nearest(to: CGPoint(x: 35, y: -50), count: 3) == 0)
        #expect(row.nearest(to: CGPoint(x: 500, y: 0), count: 3) == 2 && row.nearest(to: CGPoint(x: 10, y: 95), count: 9) == 7)
        #expect(PhotoPlaces(width: 0).columns == 1)
    }

    @Test func theRemoveMarkIsReadableOnAnyPhoto() throws {
        /// A photo of one gray, with a square of another in its top right corner.
        func photo(_ width: Int, _ height: Int, gray: CGFloat, corner: CGFloat? = nil, alpha: CGFloat = 1) throws -> CGImage {
            let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                                 space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(gray: gray, alpha: alpha)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            if let corner {
                context.setFillColor(gray: corner, alpha: 1)
                context.fill(CGRect(x: width * 2 / 3, y: height * 2 / 3, width: width, height: height))
            }
            return try #require(context.makeImage())
        }
        #expect(try PhotoMark.darkPart(photo(300, 300, gray: 0.95)).isEmpty)
        #expect(try PhotoMark.darkPart(photo(300, 300, gray: 0.1)).contains(CGRect(x: 0, y: 0, width: 24, height: 24)))
        // Only the corner matters.
        #expect(try PhotoMark.darkPart(photo(300, 300, gray: 0.1, corner: 0.9)).isEmpty)
        #expect(try !PhotoMark.darkPart(photo(300, 300, gray: 0.9, corner: 0.1)).isEmpty)
        // Beside a narrow photo, above a wide one and through a cutout, the light tile shows.
        #expect(try PhotoMark.darkPart(photo(100, 300, gray: 0)).isEmpty)
        #expect(try PhotoMark.darkPart(photo(300, 100, gray: 0)).isEmpty)
        #expect(try PhotoMark.darkPart(photo(300, 300, gray: 0, alpha: 0)).isEmpty)
        // A dark photo that ends partway under the × makes only that part white.
        let edge = try PhotoMark.darkPart(photo(200, 300, gray: 0)).maxX
        #expect(edge > 7 && edge < 16)
    }

    @Test func deletingTakesEverythingAndStaysDeleted() async throws {
        do {
            let context = try open().mainContext
            let all = try context.fetch(FetchDescriptor<Item>(sortBy: [SortDescriptor(\.position)]))
            let draft = ItemDraft(all[0], files: files)
            await draft.add([samplePNG()])
            #expect(draft.save())
            let photo = all[0].orderedImages[0].originalFile
            context.insert(ItemLink(from: all[0], to: all[1], madeByMaggie: false))
            try all[0].delete(files: files)
            #expect(!FileManager.default.fileExists(atPath: files.original(photo).path))
            #expect(!FileManager.default.fileExists(atPath: files.small(photo).path))
            #expect(try context.fetchCount(FetchDescriptor<ItemLink>()) == 0)
            #expect(try context.fetchCount(FetchDescriptor<Price>()) == 95)
        }
        folder.containers = []
        let context = try open().mainContext
        let left = try context.fetch(FetchDescriptor<Item>())
        #expect(left.count == 103 && !left.contains { $0.catalogID == "item-001" })
    }

    @Test func aFileThatIsNotAnImageIsRefused() async throws {
        let draft = ItemDraft(try items(open())[0], files: files)
        await draft.add([Data("<html>".utf8)])
        #expect(draft.fields.photos.isEmpty && !draft.message.isEmpty)
    }

    @Test func droppedFilesAreRead() async throws {
        let file = folder.url.appending(path: "drop.png")
        try samplePNG().write(to: file)
        #expect(await DroppedImage.data(from: NSItemProvider(object: file as NSURL)) == samplePNG())
        let provider = NSItemProvider(item: samplePNG() as NSData, typeIdentifier: "public.png")
        #expect(await DroppedImage.data(from: provider) == samplePNG())
    }

    @Test func aVersion2CollectionIsBackedUpAndMoved() throws {
        let store = folder.url.appending(path: "Magpie.store")
        do {
            let schema = Schema(versionedSchema: SchemaV2.self)
            let old = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: store))
            let item = SchemaV2.Item(catalogID: "item-001", position: 0, name: "Edited by hand", category: "Shoes")
            old.mainContext.insert(item)
            item.price = SchemaV2.Price(PriceDetails(originalAmount: 5, originalCurrency: "GBP", usd: nil))
            item.images.append(SchemaV2.ItemImage(originalFile: "mine.jpg", order: 0, isUploaded: true))
            item.photosTried = .now
            old.mainContext.insert(SchemaV2.CatalogImport(date: .now, itemCount: 1, failures: []))
            try old.mainContext.save()
        }
        let moved = try #require(try items(open()).first)
        #expect(moved.name == "Edited by hand" && moved.photosTried != nil)
        #expect(moved.price?.originalAmount == 5 && moved.price?.usd == nil && moved.price?.isEnteredByHand == false)
        #expect(moved.images.map(\.originalFile) == ["mine.jpg"] && moved.images[0].isUploaded)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.url.appending(path: "Backups").path).count == 1)
    }

    @Test func aVersion1CollectionIsBackedUpAndMoved() throws {
        let store = folder.url.appending(path: "Magpie.store")
        do {
            let schema = Schema(versionedSchema: SchemaV1.self)
            let old = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: store))
            let item = SchemaV1.Item(catalogID: "item-001", position: 0, name: "Edited by hand", category: "Shoes")
            old.mainContext.insert(item)
            item.price = SchemaV1.Price(PriceDetails(originalAmount: 5, originalCurrency: "USD", usd: 5))
            old.mainContext.insert(SchemaV1.CatalogImport(date: .now, itemCount: 1, failures: []))
            try old.mainContext.save()
        }
        let moved = try items(open())
        #expect(moved.map(\.name) == ["Edited by hand"])
        #expect(moved.first?.price?.usd == 5)
        let backups = folder.url.appending(path: "Backups")
        #expect(try FileManager.default.contentsOfDirectory(atPath: backups.path).count == 1)
        _ = try open()
        #expect(try FileManager.default.contentsOfDirectory(atPath: backups.path).count == 1)
    }

    /// It would cover the × that unlinks a related item. The form still scrolls.
    @Test func theFormHasNoScrollBar() async throws {
        let container = try collectionForScreen()
        try importWithoutPhotos(into: container.mainContext)
        let item = try #require(try container.mainContext.fetch(FetchDescriptor<Item>()).first)
        let view = NSHostingView(rootView: EditPage(draft: ItemDraft(item), finish: {}, delete: {}, open: { _ in }).modelContainer(container))
        view.frame = NSRect(x: 0, y: 0, width: 900, height: 548)
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        func scrolls(_ view: NSView) -> [NSScrollView] { ((view as? NSScrollView).map { [$0] } ?? []) + view.subviews.flatMap(scrolls) }
        for _ in 0..<100 where (scrolls(view).compactMap(\.documentView).map(\.frame.height).max() ?? 0) < 600 { try await Task.sleep(for: .milliseconds(50)) }
        let form = try #require(scrolls(view).max { $0.frame.height < $1.frame.height })
        #expect(try #require(form.documentView).frame.height > form.frame.height + 50)
        #expect(!form.hasVerticalScroller)
    }
}

@MainActor @Suite struct PhotoFetcherTests {
    let folder: TemporaryFolder
    let container: ModelContainer
    init() throws {
        folder = try TemporaryFolder()
        container = try Storage.open(inMemory: true)
    }

    private func fetcher(status: Int? = 200, image: @escaping @Sendable (URL) async -> Data?) -> PhotoFetcher {
        var fetcher = PhotoFetcher(context: container.mainContext)
        fetcher.files = ImageFiles(folder: folder.url)
        fetcher.pause = .zero
        fetcher.pauseForSameShop = .zero
        fetcher.page = { url in
            var page = WebFetcher.Page()
            page.status = status
            page.finalURL = url.absoluteString
            page.html = #"<script type="application/ld+json">{"@type":"Product","name":"Shop name","image":["/a.png","/tiny.png","/b.png"],"offers":{"price":"99","priceCurrency":"EUR"}}</script>"#
            return page
        }
        fetcher.image = image
        fetcher.choose = { photos, _ in .success(Maggie.PhotoChoice(keep: Array(photos.indices))) }
        return fetcher
    }

    private func addItem() throws -> Item {
        let item = Item(catalogID: "x", position: 0, name: "My name", category: "Home", url: "https://shop.example/x")
        container.mainContext.insert(item)
        try container.mainContext.save()
        return item
    }

    @Test func takesPhotosAndNothingElse() async throws {
        let item = try addItem()
        try await fetcher { $0.lastPathComponent == "tiny.png" ? samplePNG(width: 10, height: 10) : samplePNG() }.run()
        #expect(item.orderedImages.map(\.sourceURL) == ["https://shop.example/a.png", "https://shop.example/b.png"])
        #expect(item.name == "My name" && item.price == nil && item.photosTried != nil)
        // Never asked twice, even after the photos are gone.
        item.images = []
        try await fetcher { _ in Issue.record("Asked again"); return nil }.run()
    }

    @Test func leavesAnUploadedImageAlone() async throws {
        let container = container
        let item = try addItem()
        let files = ImageFiles(folder: folder.url)
        try await fetcher { _ in
            await MainActor.run {
                guard let item = try? container.mainContext.fetch(FetchDescriptor<Item>()).first else { return }
                if item.images.isEmpty { item.images.append(ItemImage(originalFile: "mine.png", order: 0, isUploaded: true)) }
            }
            return samplePNG()
        }.run()
        #expect(item.images.map(\.originalFile) == ["mine.png"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: files.folder.path) == ["Small"])
    }

    @Test func anItemDeletedWhileItsPhotosLoadIsSkipped() async throws {
        let container = container
        _ = try addItem()
        try await fetcher { _ in
            await MainActor.run {
                for item in (try? container.mainContext.fetch(FetchDescriptor<Item>())) ?? [] { container.mainContext.delete(item) }
                try? container.mainContext.save()
            }
            return samplePNG()
        }.run()
        #expect(try container.mainContext.fetchCount(FetchDescriptor<ItemImage>()) == 0)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.url.path) == ["Small"])
    }

    /// Test runs start the app itself, so make sure that never means the real collection.
    @Test func testRunsNeverOpenTheRealCollection() async {
        #expect(Startup.isTesting)
        let startup = Startup()
        await startup.opening?.value
        #expect(startup.container?.configurations.allSatisfy(\.isStoredInMemoryOnly) == true)
    }

    @Test func theLoadingScreenStaysAWhile() async throws {
        let startup = Startup()
        await startup.opening?.value
        startup.loadingTime = .milliseconds(300)
        startup.loadingAppeared()
        startup.opened(1)
        #expect(!startup.isReady)
        try await Task.sleep(for: .milliseconds(150))
        // Appearing again doesn't start it over.
        startup.loadingAppeared()
        #expect(!startup.isReady)
        try await Task.sleep(for: .milliseconds(400))
        #expect(startup.isReady)

        let slow = Startup()
        await slow.opening?.value
        slow.loadingTime = .milliseconds(20)
        slow.loadingAppeared()
        try await Task.sleep(for: .milliseconds(60))
        #expect(!slow.isReady)
        slow.opened(1)
        #expect(slow.isReady)
        // Every tile is in, and at rest, before the screen goes.
        #expect(LoadingScreen.start(of: 5) + .milliseconds(350 + 500) < LoadingScreen.time)
    }

    @Test(arguments: [nil, 503, 429]) func triesAgainLaterWhenTheShopWasNotReached(status: Int?) async throws {
        let item = try addItem()
        try await fetcher(status: status) { _ in nil }.run()
        #expect(item.photosTried == nil)
    }
}
