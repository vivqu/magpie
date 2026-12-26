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
        guard let url = Bundle.main.url(forResource: "catalog", withExtension: "csv") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try importOnce(String(contentsOf: url, encoding: .utf8), into: context)
    }
}
