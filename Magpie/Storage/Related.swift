import Foundation
import MagpieCore
import SwiftData

/// Links between saved items. A link counts both ways, whichever item it was made from.
extension Item {
    /// The database can give two objects for one item, so they're compared by what they stand for.
    func isSame(as other: Item) -> Bool { persistentModelID == other.persistentModelID }

    private var links: [ItemLink] { linksOut + linksIn }

    /// The items linked to this one, in the collection's own order.
    var related: [Item] {
        var seen: Set<PersistentIdentifier> = [persistentModelID]
        return links.filter { !$0.isRemoved }.compactMap { $0.from?.isSame(as: self) == true ? $0.to : $0.from }
            .filter { seen.insert($0.persistentModelID).inserted }
            .sorted { $0.position < $1.position }
    }

    /// The same ones as the page shows them: what's owned, then what's saved.
    var relatedOwnedFirst: [Item] {
        let related = related
        return related.filter(\.isOwned) + related.filter { !$0.isOwned }
    }

    /// Of these, the owned things of this one's type whose size or fit is written down.
    func sizedLikeThis(in items: [Item]) -> [Item] {
        guard !type.isEmpty else { return [] }
        return items.filter { $0.isOwned && $0.type == type && $0.category == category && !($0.size.isEmpty && $0.fit.isEmpty) && !$0.isSame(as: self) }
    }

    private func links(with other: Item) -> [ItemLink] { links.filter { $0.from?.isSame(as: other) == true || $0.to?.isSame(as: other) == true } }

    /// Links two items for the user, also when they were linked and removed before.
    func relate(to other: Item) {
        guard !other.isSame(as: self) else { return }
        guard let link = links(with: other).first else {
            modelContext?.insert(ItemLink(from: self, to: other, madeByMaggie: false))
            return
        }
        guard link.isRemoved else { return }
        (link.isRemoved, link.madeByMaggie) = (false, false)
    }

    /// The link is kept and marked, so Maggie never makes it again.
    func unrelate(from other: Item) { links(with: other).forEach { $0.isRemoved = true } }

    /// Links two items for Maggie. A pair that was ever linked stays as it is. Returns true for a new link.
    func suggest(_ other: Item) -> Bool {
        guard !other.isSame(as: self), let modelContext, links(with: other).isEmpty else { return false }
        modelContext.insert(ItemLink(from: self, to: other, madeByMaggie: true))
        return true
    }
}

/// Finding saved items by a few letters of what they're called.
@MainActor enum ItemSearch {
    /// Items with every typed word somewhere in the name, brand or type, in the collection's own order.
    static func matches(_ text: String, in items: [Item], leavingOut: [Item?]) -> [Item] {
        guard !text.allSatisfy(\.isWhitespace) else { return [] }
        func searched(_ item: Item) -> SearchText { TypedSearch.prepared("\(item.name) \(item.brand) \(item.type)") }
        let search = TypedSearch(text, in: items.map { [searched($0)] })
        let out = Set(leavingOut.compactMap { $0?.persistentModelID })
        return items.filter { item in
            !out.contains(item.persistentModelID) && search.words.allSatisfy { search.has($0, in: searched(item)) }
        }
    }
}
