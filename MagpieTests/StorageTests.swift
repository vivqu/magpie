import Foundation
import MagpieCore
import SwiftData
import Testing
@testable import Magpie

@MainActor @Suite struct StorageTests {
    let container: ModelContainer
    var context: ModelContext { container.mainContext }

    static let bandCounts: [PriceBand: Int] = [
        .under50: 22, .from50: 22, .from100: 33, .from250: 9, .from500: 10
    ]
    static let clothes100To250UK = 2

    init() throws {
        container = try Storage.open(inMemory: true)
    }

    private func importCatalog() throws -> CatalogImport? {
        try CatalogImporter.importBundledCatalog(into: context)
    }

    private func items() throws -> [Item] {
        try context.fetch(FetchDescriptor<Item>(sortBy: [SortDescriptor(\.position)]))
    }

    @Test func importsAll104ItemsOnce() throws {
        let record = try #require(try importCatalog())
        #expect(record.itemCount == 104)
        #expect(record.failures.isEmpty)
        #expect(try items().count == 104)
        #expect(try items().first?.catalogID == "item-001")
        #expect(try context.fetchCount(FetchDescriptor<Price>()) == 96)

        #expect(try importCatalog() == nil)
        #expect(try items().count == 104)
    }

    @Test func aLaterImportLeavesEditsAndDeletionsAlone() throws {
        _ = try importCatalog()
        let all = try items()
        all[0].name = "Changed"
        all[0].buyIn = .europe
        context.delete(all[1])
        try context.save()

        _ = try importCatalog()
        #expect(try items().count == 103)
        #expect(try items().first?.name == "Changed")
        #expect(try items().first?.buyIn == .europe)
    }

    @Test func missingPricesAreFilledOnceAndNothingElseChanges() throws {
        _ = try importCatalog()
        let all = try items()
        let clock = try #require(all.first { $0.catalogID == "item-080" })
        let towel = all[0]
        clock.price = nil
        towel.price = Price(PriceDetails(originalAmount: 1, originalCurrency: "USD", usd: 1))
        #expect(try CatalogImporter.addMissingPrices(into: context) == 1)
        #expect(all.first { $0.catalogID == "item-100" }?.price?.isEnteredByHand == true)
        #expect(clock.price?.isEnteredByHand == false)
        #expect(clock.price?.usd == 750 && towel.price?.usd == 1)

        // Vivian clears it later, and it stays cleared.
        clock.price = nil
        #expect(try CatalogImporter.addMissingPrices(into: context) == 0)
        #expect(clock.price == nil)
        #expect(try importCatalog() == nil)
    }

    /// The expected numbers were counted from catalog.csv with a separate Python script.
    @Test func filterCounts() throws {
        _ = try importCatalog()
        let all = try items()
        func count(_ filter: ItemFilter) -> Int { filter.apply(to: all).count }

        let categories = [
            "Clothes": 39, "Home": 26, "Jewelry": 16, "Beauty": 11, "Shoes": 4,
            "Bags": 2, "Tech": 2, "Hobbies": 2, "Pets": 1, "Exercise": 1,
        ]
        for (category, expected) in categories { #expect(count(ItemFilter(category: category)) == expected) }
        for (band, expected) in Self.bandCounts { #expect(count(ItemFilter(price: band)) == expected, "\(band)") }
        #expect(count(ItemFilter()) == 104)
        #expect(count(ItemFilter(buyIn: .uk)) == 8)
        #expect(count(ItemFilter(buyIn: .europe)) == 5)
        #expect(count(ItemFilter(category: "Clothes", price: .from100, buyIn: .uk)) == Self.clothes100To250UK)
    }

    /// Nothing in the catalog is tagged USA, so this uses made-up items.
    @Test func usaFilter() throws {
        let lamp = Item(position: 0, name: "Lamp", category: "Home", buyIn: .usa)
        let mug = Item(position: 1, name: "Mug", category: "Home", buyIn: .uk)
        let rug = Item(position: 2, name: "Rug", category: "Home")
        #expect(ItemFilter(buyIn: .usa).apply(to: [lamp, mug, rug]).map(\.name) == ["Lamp"])
        #expect(ItemFilter(buyIn: .uk).apply(to: [lamp, mug, rug]).map(\.name) == ["Mug"])
        #expect(ItemFilter().apply(to: [lamp, mug, rug]).count == 3)
        #expect(lamp.buyIn.tag == "US" && lamp.buyIn.label == "USA")
        #expect(BuyIn.allCases.map(\.label) == ["Anywhere", "UK", "Europe", "USA", "China", "Korea"])
        let tea = Item(position: 3, name: "Tea", category: "Home", buyIn: .china)
        #expect(ItemFilter(buyIn: .china).apply(to: [lamp, mug, rug, tea]).map(\.name) == ["Tea"] && tea.buyIn.tag == "CN")
        let bag = Item(position: 4, name: "Bag", category: "Accessories", buyIn: .korea)
        #expect(ItemFilter(buyIn: .korea).apply(to: [lamp, mug, rug, tea, bag]).map(\.name) == ["Bag"] && bag.buyIn.tag == "KR")
    }

    @Test func deletingAnItemRemovesItsPriceImagesAndLinks() throws {
        let boots = Item(position: 0, name: "Boots", category: "Shoes")
        let dress = Item(position: 1, name: "Dress", category: "Clothes")
        context.insert(boots)
        context.insert(dress)
        boots.price = Price(PriceDetails(originalAmount: 245, originalCurrency: "GBP", exchangeRate: Decimal(string: "1.2775"), rateDay: "2026-12-24", usd: Decimal(string: "312.99")!))
        boots.images.append(ItemImage(originalFile: "boots.jpg", order: 0))
        context.insert(ItemLink(from: boots, to: dress, madeByMaggie: true))
        try context.save()
        #expect(dress.linksIn.count == 1)

        context.delete(boots)
        try context.save()
        #expect(try items().map(\.name) == ["Dress"])
        #expect(try context.fetchCount(FetchDescriptor<Price>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<ItemImage>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<ItemLink>()) == 0)
    }
}

@MainActor @Suite struct SortTests {
    @Test func catalogSortsByDollars() throws {
        let container = try Storage.open(inMemory: true)
        _ = try CatalogImporter.importBundledCatalog(into: container.mainContext)
        let items = try container.mainContext.fetch(FetchDescriptor<Item>(sortBy: [SortDescriptor(\.position)]))

        let low = ItemFilter(priceOrder: .lowToHigh).apply(to: items)
        let high = ItemFilter(priceOrder: .highToLow).apply(to: items)
        #expect(low.count == 104 && high.count == 104)
        #expect(low.first?.price?.usd == 15 && high.first?.price?.usd == 2814)
        let prices = low.compactMap { $0.price?.usd }
        #expect(prices == prices.sorted())
        // The 8 without a price are last both ways, in the collection's order.
        let unpriced = items.filter { $0.price == nil }.map(\.catalogID)
        #expect(low.suffix(8).map(\.catalogID) == unpriced && high.suffix(8).map(\.catalogID) == unpriced)

        let both = ItemFilter(price: .from500, priceOrder: .lowToHigh)
        #expect(both.apply(to: items).count == 10)
        #expect(both.priceLabel == "$500 and up, low to high")
        #expect(ItemFilter(priceOrder: .highToLow).priceLabel == "Any, high to low")
        #expect(ItemFilter().apply(to: items).map(\.catalogID) == items.map(\.catalogID))
    }

    @Test func usaTagsOnlyGoOnUntaggedItems() throws {
        let container = try Storage.open(inMemory: true)
        for (id, buyIn) in [("a", BuyIn.anywhere), ("b", .uk), ("c", .anywhere)] {
            container.mainContext.insert(Item(catalogID: id, position: 0, name: id, category: "", buyIn: buyIn))
        }
        #expect(try USACheck.tag(["a", "b"], in: container.mainContext) == 1)
        let items = try container.mainContext.fetch(FetchDescriptor<Item>(sortBy: [SortDescriptor(\.catalogID)]))
        #expect(items.map(\.buyIn) == [.usa, .uk, .anywhere])
    }
}
