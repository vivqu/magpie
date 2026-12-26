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
            item.price = entry.price.map { Price($0, isEnteredByHand: entry.isPriceEnteredByHand) }
            // The files come later, from Download missing photos in Settings.
            for (order, address) in entry.imageURLs.enumerated() {
                item.images.append(ItemImage(originalFile: UUID().uuidString, sourceURL: address, order: order))
            }
            for (order, address) in entry.unusedImageURLs.enumerated() {
                item.images.append(ItemImage(originalFile: UUID().uuidString, sourceURL: address, order: entry.imageURLs.count + order, isUnused: true))
            }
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

    /// Prices were added to the catalog twice after the first import: 15 looked up at the shops, then 3 from Vivian.
    /// This brings an older collection up to date, once, and only for items that still have no price.
    /// Returns how many were added.
    @discardableResult
    static func addMissingPrices(into context: ModelContext) throws -> Int {
        // The import leaves one record, and each round of prices leaves another.
        let rounds = 3
        let done = try context.fetchCount(FetchDescriptor<CatalogImport>())
        guard (1..<rounds).contains(done) else { return 0 }
        let entries = Dictionary(Catalog.parse(try bundledCatalog()).items.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        var added = 0
        for item in try context.fetch(FetchDescriptor<Item>()) where item.price == nil {
            guard let id = item.catalogID, let entry = entries[id], let price = entry.price else { continue }
            item.price = Price(price, isEnteredByHand: entry.isPriceEnteredByHand)
            added += 1
        }
        for _ in done..<rounds { context.insert(CatalogImport(date: .now, itemCount: added, failures: [])) }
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
