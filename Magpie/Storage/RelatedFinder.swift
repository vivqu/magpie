import Foundation
import MagpieCore
import SwiftData

/// Has Maggie check a newly saved item against the collection. It runs after the save, and a failure is silent.
@MainActor
enum RelatedFinder {
    /// Off until the links Maggie made have been looked over. `defaults write com.vivqu.Magpie LinksNewItems -bool YES` switches it on.
    static let isOnKey = "LinksNewItems"
    static var isOn: Bool { UserDefaults.standard.bool(forKey: isOnKey) }

    /// Which of the others belong with the item, counted from 0. Nil when there's no answer.
    typealias Ask = @MainActor (_ item: Maggie.SavedItem, _ others: [Maggie.SavedItem]) async -> [Int]?

    /// All that's sent about an item.
    static func sent(_ item: Item) -> Maggie.SavedItem {
        Maggie.SavedItem(name: item.name, brand: item.brand, category: item.category, type: item.type, details: item.details)
    }

    static let live: Ask = { item, others in
        guard MaggieSettings.sendsPages, !Startup.isTesting, let key = try? KeychainStore.claudeKey.read(), !key.isEmpty else { return nil }
        let (answer, usage) = await Maggie().matches(for: item, among: others, key: key)
        await MainActor.run { try? UsageLog.shared.add(usage) }
        return try? answer.get()
    }

    static func run(for item: Item, in context: ModelContext, ask: Ask = live) async {
        // A fetch hides links that haven't been saved yet, and one the user removed must always be seen.
        if context.hasChanges { try? context.save() }
        guard item.url != nil, let all = try? context.fetch(FetchDescriptor<Item>(sortBy: [SortDescriptor(\.position)])) else { return }
        let others = all.filter { !$0.isSame(as: item) }
        guard let matches = await ask(sent(item), others.map(sent)) else { return }
        // Items can be deleted while Maggie is looking.
        func isSaved(_ item: Item) -> Bool { item.modelContext != nil && !item.isDeleted }
        guard isSaved(item) else { return }
        let added = matches.count { others.indices.contains($0) && isSaved(others[$0]) && item.suggest(others[$0]) }
        if added > 0 { try? context.save() }
    }
}
