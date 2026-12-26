import Foundation
import MagpieCore
import SwiftData

@MainActor
enum CatalogImporter {
    /// Imports the catalog the first time only. Returns nil if that has already happened.
    @discardableResult
    static func importOnce(_ text: String, into context: ModelContext) throws -> CatalogImport? {
        guard try context.fetchCount(FetchDescriptor<CatalogImport>()) == 0 else { return nil }

        let result = Catalog.parse(text)
        for (position, entry) in result.items.enumerated() {
            let item = Item(
                catalogID: entry.id, position: position, name: entry.name, brand: entry.brand, category: entry.category,
                type: entry.type, url: entry.url, details: entry.details, notes: entry.notes,
                recommendedBy: entry.recommendedBy, recommendedByURL: entry.recommendedByURL, buyIn: entry.buyIn,
                dateAdded: entry.dayAdded.flatMap { try? Date($0, strategy: .iso8601.year().month().day()) })
            context.insert(item)
            item.price = entry.price.map(Price.init)
        }
        let record = CatalogImport(date: .now, itemCount: result.items.count, failures: result.failures.map(\.description))
        context.insert(record)
        // One save, so a crash can't leave half the catalog behind.
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        return record
    }

    static func importBundledCatalog(into context: ModelContext) throws -> CatalogImport? {
        try importOnce(bundledCatalog(), into: context)
    }

    /// Fifteen prices were looked up after the first import. This adds them to a collection that was imported before
    /// that, once, and only to items that still have no price. Returns how many were added.
    @discardableResult
    static func addMissingPrices(into context: ModelContext) throws -> Int {
        // The import leaves one record, and this step leaves the second.
        guard try context.fetchCount(FetchDescriptor<CatalogImport>()) == 1 else { return 0 }
        let prices = Dictionary(Catalog.parse(try bundledCatalog()).items.map { ($0.id, $0.price) }, uniquingKeysWith: { $1 })
        var added = 0
        for item in try context.fetch(FetchDescriptor<Item>()) where item.price == nil {
            guard let id = item.catalogID, let price = prices[id] ?? nil else { continue }
            item.price = Price(price)
            added += 1
        }
        context.insert(CatalogImport(date: .now, itemCount: added, failures: []))
        try context.save()
        return added
    }

    private static func bundledCatalog() throws -> String {
        guard let url = Bundle.main.url(forResource: "catalog", withExtension: "csv") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try String(contentsOf: url, encoding: .utf8)
    }
}
