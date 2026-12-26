#if DEBUG
import Foundation
import MagpieCore
import SwiftData

/// Asks Maggie once which items belong together. `Magpie -SuggestLinks <results file>` writes the pairs down
/// without changing the collection. Once they've been looked over, `Magpie -AddLinks <results file>` adds them.
@MainActor
enum LinkPass {
    struct Results: Codable {
        struct End: Codable { var id, name, brand: String }
        var pairs: [[End]]
        var outcome: String
        var dollars: Decimal
    }

    private static let arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
    private static var asking: String? { arguments["SuggestLinks"] as? String }
    private static var adding: String? { arguments["AddLinks"] as? String }
    /// `-TryRelated <names, separated by semicolons>` asks about saved items as if they were new, and changes nothing.
    private static var trying: String? { arguments["TryRelated"] as? String }
    static var isAsked: Bool { asking != nil || adding != nil || trying != nil }

    static func run(in context: ModelContext) async {
        do {
            let items = try context.fetch(FetchDescriptor<Item>(sortBy: [SortDescriptor(\.position)]))
            if let asking { try await ask(about: items, writingTo: URL(filePath: asking)) }
            for name in trying?.split(separator: ";").map(String.init) ?? [] {
                guard let item = items.first(where: { $0.name == name }) else { continue }
                let others = items.filter { !$0.isSame(as: item) }
                let (before, start) = (UsageLog.shared.usage().dollars, Date.now)
                let found = await RelatedFinder.live(RelatedFinder.sent(item), others.map(RelatedFinder.sent))
                print("\(name): \(found.map { "\($0.map { others[$0].name })" } ?? "no answer"), $\(UsageLog.shared.usage().dollars - before), \(Int(Date.now.timeIntervalSince(start))) s")
            }
            if let adding {
                let results = try JSONDecoder().decode(Results.self, from: Data(contentsOf: URL(filePath: adding)))
                print("Links added: \(add(results, to: items)) of \(results.pairs.count)")
                try context.save()
            }
        } catch { print(error.localizedDescription) }
    }

    private static func end(_ item: Item) -> Results.End { Results.End(id: item.catalogID ?? "", name: item.name, brand: item.brand) }

    private static func ask(about items: [Item], writingTo file: URL) async throws {
        guard let key = try KeychainStore.claudeKey.read(), !key.isEmpty else { return print("No key") }
        let (answer, usage) = await Maggie(patience: 400).link(items.map(RelatedFinder.sent), key: key)
        try UsageLog.shared.add(usage)
        var results = Results(pairs: [], outcome: "read", dollars: usage.dollars)
        switch answer {
        case .success(let links): results.pairs = links.map { [end(items[$0.first]), end(items[$0.second])] }
        case .failure(let problem): results.outcome = "\(problem)"
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        try encoder.encode(results).write(to: file)
        print("\(results.outcome): \(results.pairs.count) links, $\(results.dollars)")
    }

    /// Items that have gone or changed their name since are left out.
    static func add(_ results: Results, to items: [Item]) -> Int {
        func find(_ wanted: Results.End) -> Item? { items.first { ($0.catalogID ?? "") == wanted.id && $0.name == wanted.name && $0.brand == wanted.brand } }
        return results.pairs.count { pair in
            guard pair.count == 2, let one = find(pair[0]), let other = find(pair[1]) else { return false }
            return one.suggest(other)
        }
    }
}
#endif
