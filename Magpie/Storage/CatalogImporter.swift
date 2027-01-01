import Foundation
import MagpieCore
import SwiftData

/// Turns a row of a CSV file into an item. Magpie comes with no items of its own.
@MainActor
enum CatalogImporter {
    /// Adds one item without saving.
    @discardableResult
    static func insert(_ entry: CatalogItem, at position: Int, into context: ModelContext) -> Item {
        let item = Item(
            catalogID: entry.id, position: position, name: entry.name, brand: entry.brand, category: entry.category,
            type: entry.type, url: entry.url, details: entry.details, notes: entry.notes,
            recommendedBy: entry.recommendedBy, recommendedByURL: entry.recommendedByURL, buyIn: entry.buyIn,
            dateAdded: entry.dayAdded.flatMap { try? Date($0, strategy: .iso8601.year().month().day()) })
        (item.isOwned, item.size, item.fit) = (entry.isOwned, entry.size, entry.fit)
        item.dateBought = entry.dayBought.flatMap { try? Date($0, strategy: .iso8601.year().month().day()) }
        context.insert(item)
        item.price = entry.price.map { Price($0, isEnteredByHand: entry.isPriceEnteredByHand) }
        // The files come later, from Download missing photos in Settings.
        for (order, address) in entry.imageURLs.enumerated() {
            item.images.append(ItemImage(originalFile: UUID().uuidString, sourceURL: address, order: order))
        }
        return item
    }
}
