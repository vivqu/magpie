import Foundation
import MagpieCore
import SwiftData
import Testing
@testable import Magpie

@MainActor @Suite struct StorageTests {
    let container: ModelContainer
    var context: ModelContext { container.mainContext }

    static let bandCounts: [PriceBand: Int] = [
        .under50: 17, .from50: 18, .from100: 25, .from250: 9, .from500: 9, .noPrice: 26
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
        #expect(try context.fetchCount(FetchDescriptor<Price>()) == 78)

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

    /// The expected numbers were counted from catalog.csv with a separate Python script.
    @Test func filterCounts() throws {
        _ = try importCatalog()
        let all = try items()
        func count(_ filter: ItemFilter) -> Int { all.count(where: filter.includes) }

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
