import Foundation
import MagpieCore
import SwiftData
import Testing
@testable import Magpie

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

    @Test func whatVivianTypesIsKept() async throws {
        let draft = await draft(reader(), typing: {
            $0.fields.name = "My boots"
            $0.fields.details = "Mine"
            $0.fields.category = "Clothes"
            $0.fields.buyIn = .europe
            $0.fields.price = PriceDetails(originalAmount: 10, originalCurrency: "USD", usd: 10)
        })
        #expect(draft.fields.name == "My boots" && draft.fields.details == "Mine" && draft.fields.buyIn == .europe)
        #expect(draft.fields.category == "Clothes" && draft.fields.type.isEmpty)
        #expect(draft.save())
        #expect(draft.item?.price?.usd == 10 && draft.item?.price?.isEnteredByHand == true)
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
