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

    private func items() throws -> [Item] {
        try context.fetch(FetchDescriptor<Item>(sortBy: [SortDescriptor(\.position)]))
    }

    /// Whoever opens Magpie for the first time gets their own empty collection, not someone else's list.
    @Test func theAppComesWithNoItems() throws {
        #expect(try items().isEmpty)
        #expect(Bundle.main.urls(forResourcesWithExtension: "csv", subdirectory: nil)?.isEmpty != false)
    }

    @Test func theSampleImportsWhole() throws {
        try importSample(into: context)
        #expect(try items().count == 104)
        #expect(try items().first?.catalogID == "item-001")
        #expect(try context.fetchCount(FetchDescriptor<Price>()) == 96)
    }

    /// The expected numbers were counted from the sample with a separate Python script.
    @Test func filterCounts() throws {
        try importSample(into: context)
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

    /// Made-up items, one for each place.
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

@MainActor @Suite struct OwnedStorageTests {
    /// Everything saved before there was a Collection tab is something the user wants, not something they have.
    @Test func anOlderCollectionOpensWithNothingOwned() throws {
        let folder = try TemporaryFolder()
        let store = folder.url.appending(path: "Magpie.store")
        do {
            let schema = Schema(versionedSchema: SchemaV6.self)
            let old = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: store))
            let boots = SchemaV6.Item(position: 0, name: "Boots", category: "Shoes", notes: "Half a size up")
            let dress = SchemaV6.Item(position: 1, name: "Dress", category: "Clothes")
            old.mainContext.insert(boots)
            old.mainContext.insert(dress)
            boots.price = SchemaV6.Price(PriceDetails(originalAmount: 98, originalCurrency: "USD", usd: 98))
            boots.images.append(SchemaV6.ItemImage(originalFile: "boots.png", order: 0, isUploaded: true))
            old.mainContext.insert(SchemaV6.ItemLink(from: boots, to: dress, madeByMaggie: false))
            try old.mainContext.save()
        }
        let container = try Storage.open(in: folder.url)
        let items = try container.mainContext.fetch(FetchDescriptor<Item>(sortBy: [SortDescriptor(\.position)]))
        #expect(items.map(\.name) == ["Boots", "Dress"] && items.allSatisfy { !$0.isOwned && $0.size.isEmpty && $0.fit.isEmpty && $0.dateBought == nil })
        #expect(items[0].notes == "Half a size up" && items[0].price?.usd == 98 && items[0].images.map(\.originalFile) == ["boots.png"])
        #expect(items[0].related.map(\.name) == ["Dress"])
        let backups = try FileManager.default.contentsOfDirectory(atPath: folder.url.appending(path: "Backups").path)
        #expect(backups.count == 1 && backups[0].hasSuffix("from version 6.0.0"))
    }
}

@MainActor @Suite struct SortTests {
    @Test func aCollectionSortsByDollars() throws {
        let container = try Storage.open(inMemory: true)
        try importSample(into: container.mainContext)
        let items = try container.mainContext.fetch(FetchDescriptor<Item>(sortBy: [SortDescriptor(\.position)]))

        let low = ItemFilter(priceOrder: .lowToHigh).apply(to: items)
        let high = ItemFilter(priceOrder: .highToLow).apply(to: items)
        #expect(low.count == 104 && high.count == 104)
        #expect(low.first?.price?.usd == Decimal(string: "10.66") && high.first?.price?.usd == Decimal(string: "2970.80"))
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
