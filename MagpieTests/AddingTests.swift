import AppKit
import MagpieCore
import SwiftData
import Testing
@testable import Magpie

private func stripedPNG() -> Data {
    let context = CGContext(data: nil, width: 600, height: 600, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    for stripe in 0..<6 {
        context.setFillColor(gray: stripe.isMultiple(of: 2) ? 0.2 : 0.9, alpha: 1)
        context.fill(CGRect(x: stripe * 100, y: 0, width: 100, height: 600))
    }
    return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
}

/// Adding from a link, with made-up shops, rates and answers in place of the network and Claude.
@MainActor @Suite struct AddingTests {
    let folder: TemporaryFolder
    let container: ModelContainer
    var context: ModelContext { container.mainContext }
    var files: ImageFiles { ImageFiles(folder: folder.url) }

    init() throws {
        folder = try TemporaryFolder()
        container = try Storage.open(inMemory: true)
        context.insert(Item(position: 0, name: "Saved mug", category: "Home", url: "https://shop.example/products/mug"))
        try context.save()
    }

    static let product = #"<script type="application/ld+json">{"@type":"Product","name":"Boots","brand":"Jo","image":["/a.png","/b.png"],"offers":{"price":"245","priceCurrency":"GBP"}}</script>"#
    static let words = "<main>" + (0..<30).map { "<p>Detail \($0) of the boots</p>" }.joined() + "</main>"

    nonisolated static func answer() -> Maggie.Answer {
        var answer = Maggie.Answer()
        (answer.category, answer.type, answer.details, answer.buyIn) = ("Shoes", "Boots", "Suede ankle boots.", .uk)
        return answer
    }

    private func reader(
        html: String = product + words, status: Int? = 200, finalURL: String? = nil,
        rate: ExchangeRate? = ExchangeRate(toUSD: Decimal(string: "1.2775")!, day: "2026-12-24"),
        ask: @escaping @Sendable (Maggie.Page) async -> Result<Maggie.Answer, Maggie.Problem>? = { _ in .success(answer()) }
    ) -> ShopReader {
        ShopReader(page: { WebFetcher.Page(status: status, finalURL: finalURL ?? $0.absoluteString, html: html) },
                   image: { _ in samplePNG() }, rate: { _ in rate }, ask: ask,
                   choose: { photos, _ in .success(Maggie.PhotoChoice(keep: Array(photos.indices))) })
    }

    private func draft(_ reader: ShopReader, link: String = "https://shop.example/products/boots", typing: (ItemDraft) -> Void = { _ in }) async -> ItemDraft {
        let draft = ItemDraft(newIn: context, link: link, files: files)
        draft.startReading(with: reader)
        typing(draft)
        await draft.finishReading()
        return draft
    }

    private func count() throws -> Int { try context.fetchCount(FetchDescriptor<Item>()) }

    @Test func aLinkBecomesASavedItem() async throws {
        let draft = await draft(reader())
        #expect(draft.message.isEmpty && !draft.isReading && draft.canSave)
        // What's typed stays in its own line.
        draft.fields.recommendedBy = "Best towels example.com/towels"
        draft.fields.recommendedByURL = "https://example.com/post"
        #expect(draft.save())
        let item = try #require(draft.item)
        #expect(item.name == "Boots" && item.brand == "Jo" && item.category == "Shoes" && item.type == "Boots")
        #expect(item.details == "Suede ankle boots." && item.buyIn == .uk && item.dateAdded != nil && item.catalogID == nil)
        #expect(item.price?.usd == Decimal(string: "312.99") && item.price?.rateDay == "2026-12-24")
        #expect(item.price?.originalAmount == 245 && item.price?.originalCurrency == "GBP" && item.price?.isEnteredByHand == false)
        #expect(item.orderedImages.map(\.sourceURL) == ["https://shop.example/a.png", "https://shop.example/b.png"])
        #expect(item.recommendedBy == "Best towels example.com/towels" && item.recommendedByURL == "https://example.com/post")
        #expect(try context.fetch(FetchDescriptor<Item>(sortBy: [SortDescriptor(\.position)])).first === item)
    }

    @Test func whatTheUserTypesIsKept() async throws {
        let draft = await draft(reader(), typing: {
            $0.fields.name = "My boots"
            $0.fields.details = "Mine"
            $0.fields.category = "Clothes"
            $0.pickPlace(.europe)
            $0.fields.price = PriceDetails(originalAmount: 10, originalCurrency: "USD", usd: 10)
        })
        #expect(draft.fields.name == "My boots" && draft.fields.details == "Mine" && draft.fields.buyIn == .europe)
        #expect(draft.fields.category == "Clothes" && draft.fields.type.isEmpty)
        #expect(draft.save())
        #expect(draft.item?.price?.usd == 10 && draft.item?.price?.isEnteredByHand == true)
    }

    @Test func buyInComesFromTheBrandsNewestItem() async throws {
        context.insert(Item(position: -1, name: "Old", brand: "Jo", category: "Shoes", buyIn: .usa))
        context.insert(Item(position: -2, name: "New", brand: " JO ", category: "Shoes", buyIn: .europe))
        try context.save()
        // It wins over what Maggie found, and is there when Maggie found nothing or couldn't be asked.
        #expect(await draft(reader()).fields.buyIn == .europe)
        #expect(await draft(reader(ask: { _ in .success(Maggie.Answer()) })).fields.buyIn == .europe)
        #expect(await draft(reader(ask: { _ in nil })).fields.buyIn == .europe)
        // An item that can be bought anywhere leaves it to Maggie.
        context.insert(Item(position: -3, name: "Newest", brand: "Jo", category: "Shoes"))
        try context.save()
        #expect(await draft(reader()).fields.buyIn == .uk)
    }

    @Test func buyInIsWhereANewBrandIsFrom() async throws {
        var answer = Maggie.Answer()
        (answer.origin, answer.buyIn) = (.korea, .uk)
        let found = answer
        #expect(await draft(reader(ask: { _ in .success(found) })).fields.buyIn == .korea)
        // The brand's saved items come first.
        context.insert(Item(position: -1, name: "Old", brand: "Jo", category: "Shoes", buyIn: .usa))
        #expect(await draft(reader(ask: { _ in .success(found) })).fields.buyIn == .usa)
    }

    @Test func buyInFollowsATypedBrandUntilTheUserPicks() async throws {
        context.insert(Item(position: -1, name: "Coat", brand: "Jo", category: "Clothes", buyIn: .china))
        try context.save()
        let draft = ItemDraft(newIn: context, files: files)
        func type(_ brand: String) { draft.fields.brand = brand; draft.fillPlace() }
        type("Jo")
        #expect(draft.fields.buyIn == .china)
        type("Jo Malone")
        #expect(draft.fields.buyIn == .anywhere)
        draft.pickPlace(.anywhere)
        type("Jo")
        #expect(draft.fields.buyIn == .anywhere)
        // Editing a saved item never changes it by itself.
        let mug = try #require(try context.fetch(FetchDescriptor<Item>()).first { $0.name == "Saved mug" })
        let edit = ItemDraft(mug, files: files)
        edit.fields.brand = "Jo"
        edit.fillPlace()
        #expect(edit.fields.buyIn == .anywhere)
    }

    @Test func aNewItemIsSavedExactlyAsTheFormSays() async throws {
        let mug = try #require(try context.fetch(FetchDescriptor<Item>()).first)
        let draft = await draft(reader())
        #expect(draft.fields.buyIn == .uk && draft.fields.url == "https://shop.example/products/boots")
        let filled = draft.fields
        // A new link changes nothing else, and isn't read.
        draft.fields.url = "https://other.example/products/boots-2"
        await draft.finishReading()
        var expected = filled
        expected.url = "https://other.example/products/boots-2"
        #expect(draft.fields == expected && !draft.isReading)
        (draft.fields.name, draft.fields.brand, draft.fields.buyIn) = ("Tall boots", "", .anywhere)
        (draft.fields.category, draft.fields.type) = ("Hobbies", "Cookbooks")
        (draft.fields.details, draft.fields.notes) = ("Brown", "Size 38")
        draft.toggleRelated(mug)
        draft.startEditingPrice()
        (draft.priceText, draft.priceCurrency) = ("99", "USD")
        #expect(draft.save())
        let item = try #require(draft.item)
        #expect(item.name == "Tall boots" && item.brand.isEmpty && item.buyIn == .anywhere && item.url == "https://other.example/products/boots-2")
        #expect(item.category == "Hobbies" && item.type == "Cookbooks" && item.details == "Brown" && item.notes == "Size 38")
        #expect(item.price?.usd == 99 && item.price?.isEnteredByHand == true && item.related.map(\.name) == ["Saved mug"])
        // Edit opens with the same fields.
        let edit = ItemDraft(item, files: files)
        #expect(edit.fields.name == "Tall boots" && edit.fields.buyIn == .anywhere && edit.fields.url == item.url && edit.fields.photos.count == 2)
    }

    @Test func aLinkCanBeAddedToAnItemFromPhotos() async throws {
        let draft = ItemDraft(newIn: context, files: files)
        await draft.add([samplePNG()])
        #expect(draft.fields.url.isEmpty && draft.fields.buyIn == .anywhere && !draft.isReading)
        (draft.fields.name, draft.fields.url, draft.fields.buyIn) = ("Lamp", "shop.example/lamp", .china)
        #expect(!draft.isReading && draft.save())
        #expect(draft.item?.url == "https://shop.example/lamp" && draft.item?.buyIn == .china && draft.item?.orderedImages.count == 1)
    }

    @Test func whatArrivesLateNeverReplacesWhatTheUserDid() async throws {
        let mug = try #require(try context.fetch(FetchDescriptor<Item>()).first)
        let gate = AsyncStream<Void>.makeStream()
        let draft = ItemDraft(newIn: context, link: "https://shop.example/products/boots", files: files)
        draft.startReading(with: reader(ask: { _ in
            for await _ in gate.stream { break }
            var answer = Self.answer()
            (answer.name, answer.brand) = ("Maggie's name", "Maggie's brand")
            return .success(answer)
        }))
        // Everything the page itself gives is in, and Maggie hasn't answered.
        while draft.waiting != [.buyIn, .type, .details] { try await Task.sleep(for: .milliseconds(5)) }
        (draft.fields.name, draft.fields.brand, draft.fields.price) = ("Mine", "", nil)
        draft.fields.url = "https://shop.example/mine"
        gate.continuation.yield()
        await draft.finishReading()
        #expect(draft.fields.name == "Mine" && draft.fields.brand.isEmpty && draft.fields.price == nil && draft.fields.url == "https://shop.example/mine")
        #expect(draft.fields.buyIn == .uk && draft.fields.type == "Boots")
        draft.discard()

        // A link that turns out to be saved already keeps what's been changed too.
        let short = await self.draft(reader(finalURL: "https://www.shop.example/products/mug"), link: "https://sho.rt/x", typing: {
            $0.fields.url = "https://shop.example/new-mug"
            $0.toggleRelated(mug)
        })
        #expect(short.duplicate === mug && short.fields.url == "https://shop.example/new-mug" && short.fields.related.map(\.name) == ["Saved mug"])
        short.discard()
    }

    @Test func aPageThatCannotBeReadIsSavedByHand() async throws {
        let draft = await draft(reader(html: "Are you a robot?", status: 403, ask: { _ in Issue.record("Asked Claude"); return nil }))
        #expect(draft.isUnread && draft.message.hasPrefix("This shop’s page couldn’t be read.") && !draft.canSave)
        draft.fields.name = "Lamp"
        #expect(draft.canSave && draft.save())
        #expect(draft.item?.url == "https://shop.example/products/boots" && draft.item?.price == nil && draft.item?.category == "")
    }

    @Test func aProblemWithClaudeStillLeavesASavableForm() async throws {
        let draft = await draft(reader(ask: { _ in .failure(.keyNotAccepted) }))
        #expect(draft.message == Maggie.Problem.keyNotAccepted.message && draft.canSave && draft.fields.price != nil)
        #expect(draft.save())
        let quiet = await self.draft(reader(ask: { _ in nil }), link: "https://shop.example/products/other")
        #expect(quiet.message.isEmpty && quiet.canSave)
        quiet.discard()
    }

    @Test func aForeignNameWaitsForMaggie() async throws {
        let html = #"<html lang="de">"# + Self.product + "<main>" + (0..<20).map { "<p>Diese Stiefel sind aus weichem Leder und werden von Hand gefertigt, Teil \($0).</p>" }.joined() + "</main>"
        let draft = await draft(reader(html: html, ask: { page in
            #expect(page.isForeign && page.needsName)
            var answer = Self.answer()
            answer.name = "Soft boots"
            return .success(answer)
        }))
        #expect(draft.fields.name == "Soft boots")
        draft.discard()
        let without = await self.draft(reader(html: html, ask: { _ in .failure(.busy) }))
        #expect(without.fields.name == "Boots")
        without.discard()
    }

    @Test func somethingOwnedGoesToCollection() async throws {
        let draft = ItemDraft(newIn: context, link: "https://shop.example/products/boots", isOwned: true, files: files)
        #expect(!draft.hasChanges)
        draft.startReading(with: reader())
        await draft.finishReading()
        #expect(draft.save())
        let boots = try #require(draft.item)
        // The shop's price isn't what was paid, and the brand's country isn't where it was bought.
        #expect(boots.isOwned && !boots.name.isEmpty && boots.price == nil && boots.buyIn == .anywhere && !draft.hasMoved)

        // Found again as something to want, the same link says so, and a second copy goes to Saved.
        let again = await self.draft(reader())
        #expect(again.duplicate?.isSame(as: boots) == true && !again.fields.isOwned)
        #expect(again.save() && again.item?.isOwned == false && boots.isOwned)
    }

    /// An owned item with one of the user's photos and one from a shop, and no link.
    private func owned() throws -> Item {
        let item = Item(position: 1, name: "My boots", category: "Shoes", type: "Boots")
        item.isOwned = true
        context.insert(item)
        item.images = [ItemImage(originalFile: try #require(try files.save(samplePNG())), order: 0, isUploaded: true),
                       ItemImage(originalFile: try #require(try files.save(samplePNG())), sourceURL: "https://shop.example/a.png", order: 1)]
        try context.save()
        return item
    }

    @Test func aPastedProductPageFillsOnlyWhatIsEmpty() async throws {
        let item = try owned()
        let before = item.orderedImages.map(\.originalFile)
        let draft = ItemDraft(item, files: files)
        draft.fields.url = "https://shop.example/products/boots"
        // Whatever Maggie keeps, what the item had isn't hers to leave out.
        var reader = reader()
        reader.choose = { photos, _ in .success(Maggie.PhotoChoice(keep: [])) }
        // Not like the ones it has, or it would count as one of them.
        reader.image = { _ in stripedPNG() }
        draft.readPastedPage(with: reader)
        #expect(draft.isReading && !draft.canSave)
        await draft.finishReading()
        #expect(draft.fields.name == "My boots" && draft.fields.brand == "Jo" && draft.fields.type == "Boots" && draft.fields.details == "Suede ankle boots.")
        #expect(draft.fields.price == nil && draft.fields.buyIn == .anywhere)
        // The photo it already had from that address isn't added twice.
        #expect(draft.fields.photos.prefix(2).map(\.file) == before && draft.fields.photos.count == 3)
        #expect(draft.foundOnPage == "Brand, description and 1 shop photo came from this page")
        #expect(draft.canSave && draft.save())
        #expect(item.isOwned && item.url == "https://shop.example/products/boots" && item.orderedImages.count == 3)
        #expect(item.price == nil)
        #expect(item.orderedImages.allSatisfy { FileManager.default.fileExists(atPath: files.original($0.originalFile).path) })
    }

    @Test func aPastedPageIsReadOnlyForSomethingOwnedWithoutOne() async throws {
        let unread = reader(ask: { _ in Issue.record("Asked Claude"); return nil })
        let mug = try #require(try context.fetch(FetchDescriptor<Item>()).first)
        let saved = ItemDraft(mug, files: files)
        saved.fields.url = "https://shop.example/products/boots"
        saved.readPastedPage(with: unread)
        mug.isOwned = true
        let linked = ItemDraft(mug, files: files)
        linked.fields.url = "https://shop.example/products/boots"
        linked.readPastedPage(with: unread)
        let typed = ItemDraft(try owned(), files: files)
        typed.fields.url = "not a link"
        typed.readPastedPage(with: unread)
        #expect(!saved.isReading && !linked.isReading && !typed.isReading)
    }

    @Test func aPageThatCannotBeReadLeavesAnOwnedItemAsItWas() async throws {
        let item = try owned()
        let draft = ItemDraft(item, files: files)
        draft.fields.url = "https://shop.example/products/boots"
        let fields = draft.fields
        draft.readPastedPage(with: reader(html: "", status: 403))
        await draft.finishReading()
        #expect(draft.fields == fields && draft.message == "This shop’s page couldn’t be read. The link is kept." && draft.canSave)
        // Cancelling halfway leaves no files behind.
        let count = try FileManager.default.subpathsOfDirectory(atPath: folder.url.path).count
        let cancelled = ItemDraft(item, files: files)
        cancelled.fields.url = "https://shop.example/products/boots"
        cancelled.readPastedPage(with: reader())
        await cancelled.finishReading()
        cancelled.discard()
        #expect(try FileManager.default.subpathsOfDirectory(atPath: folder.url.path).count == count)
    }

    @Test func thePhotosAddedOnThePageGoBeforeTheShops() async throws {
        let item = try owned()
        let before = item.orderedImages.map(\.originalFile)
        let draft = ItemDraft(item, files: files)
        let added = await draft.addOwn([samplePNG(width: 300)])
        #expect(draft.fields.photos.map(\.file) == [before[0], added, before[1]])
        #expect(draft.save() && item.orderedImages.count == 3)
    }

    @Test func anOwnedItemShowsOnlyWhatIsFilledIn() throws {
        let item = Item(position: 0, name: "Jeans", category: "Clothes")
        context.insert(item)
        func rows() -> [String] { OwnedRow.all(of: item).map { "\($0.label): \($0.text)" } }
        #expect(rows() == ["Type: Clothes"])
        item.fit = " \n"
        #expect(rows() == ["Type: Clothes"])
        (item.size, item.fit, item.notes, item.brand, item.url, item.buyIn) = ("28", "Long", "Hem", "Jo", "https://www.shop.example/jeans", .uk)
        item.dateBought = try Date("2027-01-01T00:00:00Z", strategy: .iso8601)
        #expect(rows() == ["Size: 28", "Fit: Long", "Product page: ", "Bought: 1 January 2027", "Bought in: UK", "Type: Clothes", "Notes: Hem"])
        #expect(OwnedRow.host(of: try #require(OwnedRow.all(of: item)[2].link)) == "shop.example")
    }

    @Test func aSavedLinkIsRecognised() async throws {
        let unused = reader(ask: { _ in Issue.record("Asked Claude"); return nil })
        let same = await draft(unused, link: "https://shop.example/collections/all/products/mug?variant=2")
        #expect(same.duplicate?.name == "Saved mug" && same.message == "You already saved this.")
        same.discard()
        #expect(try count() == 1)
        // Also when the link only leads there.
        let short = await draft(reader(finalURL: "https://www.shop.example/products/mug", ask: unused.ask), link: "https://sho.rt/x")
        #expect(short.duplicate != nil && short.fields.name == "Saved mug")
        #expect(short.save())
        #expect(try count() == 2)
    }

    @Test func savingAgainCopiesThePhotoFiles() async throws {
        let first = await draft(reader())
        #expect(first.save())
        let again = await draft(reader())
        #expect(again.duplicate === first.item && again.save())
        let (one, two) = (try #require(first.item), try #require(again.item))
        #expect(two.images.count == 2 && Set(one.images.map(\.originalFile)).isDisjoint(with: two.images.map(\.originalFile)))
        try two.delete(files: files)
        #expect(one.images.allSatisfy { FileManager.default.fileExists(atPath: files.original($0.originalFile).path) })
    }

    @Test func cancellingLeavesNothingBehind() async throws {
        let draft = ItemDraft(newIn: context, link: "https://shop.example/products/boots", files: files)
        draft.startReading(with: reader(ask: { _ in
            await MainActor.run { draft.discard() }
            return .success(Self.answer())
        }))
        await draft.finishReading()
        #expect(draft.fields.category.isEmpty)
        #expect(try count() == 1)
        let left = try FileManager.default.subpathsOfDirectory(atPath: folder.url.path).filter { $0.hasSuffix(".png") }
        #expect(left.isEmpty)
    }

    @Test func anOfflinePriceIsConvertedLater() async throws {
        let draft = await draft(reader(rate: nil))
        #expect(draft.fields.price?.usd == nil && draft.save())
        try await PriceConverter.run(in: context) { _ in nil }
        #expect(draft.item?.price?.usd == nil)
        try await PriceConverter.run(in: context) { _ in ExchangeRate(toUSD: 2, day: "2026-12-28") }
        #expect(draft.item?.price?.usd == 490 && draft.item?.price?.rateDay == "2026-12-28")
        try await PriceConverter.run(in: context) { _ in Issue.record("Asked again"); return nil }
    }

    @Test func aTypedCurrencyUsesTheLatestRate() async throws {
        let draft = ItemDraft(newIn: context, files: files)
        draft.startEditingPrice()
        draft.priceCurrency = "EUR"
        draft.priceText = "100"
        await draft.loadRate { _ in ExchangeRate(toUSD: Decimal(string: "1.1")!, day: "2026-12-24") }
        #expect(draft.typedPrice == .some(PriceDetails(
            originalAmount: 100, originalCurrency: "EUR", exchangeRate: Decimal(string: "1.1"), rateDay: "2026-12-24", usd: 110)))
    }
}
