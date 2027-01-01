import Foundation
import MagpieCore
import SwiftData

/// The collection as a CSV file: everything but the photo files themselves.
@MainActor
enum CollectionFile {
    static func text(in context: ModelContext) throws -> String {
        let items = try context.fetch(FetchDescriptor<Item>(sortBy: [SortDescriptor(\.position)]))
        // An id lets an import tell which items are here already, so an item keeps the one it's given.
        for item in items where item.catalogID == nil { item.catalogID = "added-\(UUID().uuidString.prefix(8).lowercased())" }
        if context.hasChanges { try context.save() }
        return Catalog.text(for: items.map(row))
    }

    private static func row(_ item: Item) -> CatalogItem {
        var row = CatalogItem(
            id: item.catalogID ?? "", name: item.name, brand: item.brand, category: item.category, type: item.type,
            price: item.price?.details, isPriceEnteredByHand: item.price?.isEnteredByHand ?? false, url: item.url,
            imageURLs: item.orderedImages.compactMap(\.sourceURL).filter(isWebAddress), buyIn: item.buyIn,
            recommendedBy: item.recommendedBy, recommendedByURL: item.recommendedByURL, details: item.details, notes: item.notes,
            dayAdded: item.dateAdded?.formatted(.iso8601.year().month().day()))
        (row.isOwned, row.size, row.fit) = (item.isOwned, item.size, item.fit)
        row.dayBought = item.dateBought?.formatted(.iso8601.year().month().day())
        // A link is written once, with the item it was made from.
        for link in item.linksOut.sorted(by: { ($0.to?.position ?? 0) < ($1.to?.position ?? 0) }) {
            guard let id = link.to?.catalogID else { continue }
            if link.isRemoved { row.relatedRemoved.append(id) } else if link.madeByMaggie { row.relatedByMaggie.append(id) } else { row.related.append(id) }
        }
        return row
    }

    private static func isWebAddress(_ address: String) -> Bool {
        guard !address.contains(where: \.isWhitespace), let url = URL(string: address) else { return false }
        return ["http", "https"].contains(url.scheme?.lowercased()) && url.host() != nil
    }

    struct Import: Equatable {
        /// Items that aren't in the collection.
        var new: [CatalogItem]
        /// How many are, and so are left alone.
        var here: Int
        /// Rows that can't be read.
        var failures: [CatalogFailure]
        var count: Int { new.count + here + failures.count }
    }

    static func check(_ text: String, in context: ModelContext) throws -> Import {
        try check(Catalog.parse(text), in: context)
    }

    static func check(_ result: CatalogResult, in context: ModelContext) throws -> Import {
        let ids = Set(try context.fetch(FetchDescriptor<Item>()).compactMap(\.catalogID))
        let new = result.items.filter { !ids.contains($0.id) }
        return Import(new: new, here: result.items.count - new.count, failures: result.failures)
    }

    /// Adds the new items after the others. Items that are here already never change.
    static func add(_ entries: [CatalogItem], to context: ModelContext) throws {
        let items = try context.fetch(FetchDescriptor<Item>(sortBy: [SortDescriptor(\.position)]))
        var byID = Dictionary(items.compactMap { item in item.catalogID.map { ($0, item) } }, uniquingKeysWith: { first, _ in first })
        let new = entries.filter { byID[$0.id] == nil }
        let start = (items.last?.position ?? -1) + 1
        for (index, entry) in new.enumerated() { byID[entry.id] = CatalogImporter.insert(entry, at: start + index, into: context) }

        var linked: Set<Set<String>> = []
        for entry in new {
            for (ids, madeByMaggie, isRemoved) in [(entry.related, false, false), (entry.relatedByMaggie, true, false), (entry.relatedRemoved, false, true)] {
                for id in ids where id != entry.id && linked.insert([entry.id, id]).inserted { link(entry.id, id, madeByMaggie, isRemoved) }
            }
        }
        // An item that's here already can be the one a link was made from, but only links to a new item are added.
        func link(_ from: String, _ to: String, _ madeByMaggie: Bool, _ isRemoved: Bool) {
            guard let from = byID[from], let to = byID[to] else { return }
            let link = ItemLink(from: from, to: to, madeByMaggie: madeByMaggie)
            link.isRemoved = isRemoved
            context.insert(link)
        }
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
}
