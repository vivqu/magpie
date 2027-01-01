#if DEBUG
import AppKit
import MagpieCore
import SwiftData

/// Asks Maggie about every saved link, one at a time, and writes down which items the page says are
/// from the US or sold only there.
/// It changes nothing in the collection: `Magpie -CheckUSA <results file>`
/// Once the results have been looked over, `Magpie -TagUSA <file with one catalog id per line>` adds the tags.
@MainActor
enum USACheck {
    struct Row: Codable {
        var id, name, link, tag, answer, quote, outcome: String
        var dollars: Decimal
    }

    /// Set to warn before building and testing passes $10 in all.
    static let budget: Decimal = 9
    private static let arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
    static var results: String? { arguments["CheckUSA"] as? String }
    static var chosen: String? { arguments["TagUSA"] as? String }

    static func run(_ file: String, in context: ModelContext) async {
        let items = (try? context.fetch(FetchDescriptor<Item>(sortBy: [SortDescriptor(\.position)]))) ?? []
        let reader = ShopReader.live
        var (rows, spent): ([Row], Decimal) = ([], 0)
        for item in items {
            guard let link = item.url, let url = URL(string: link).flatMap(WebFetcher.publicLink) else { continue }
            var row = Row(id: item.catalogID ?? "", name: item.name, link: link, tag: item.buyIn.rawValue, answer: "", quote: "", outcome: "", dollars: 0)
            // One call costs a few cents at most.
            if spent >= budget - 0.1 {
                row.outcome = "stopped at the budget"
            } else if let page = await reader.words(of: reader.product(at: url)) {
                let before = UsageLog.shared.usage().dollars
                switch await reader.ask(page) {
                case .success(let answer):
                    (row.answer, row.quote, row.outcome) = (answer.buyIn?.rawValue ?? "", answer.buyInQuote ?? "", "read")
                    if page.shipping.count < 40 { row.outcome = "read, but it says nothing about shipping" }
                case .failure(let problem): row.outcome = "Claude: \(problem)"
                case nil: row.outcome = "Claude is switched off"
                }
                row.dollars = UsageLog.shared.usage().dollars - before
                spent += row.dollars
            } else {
                row.outcome = "page not read"
            }
            rows.append(row)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            try? encoder.encode(rows).write(to: URL(filePath: file))
        }
        NSApp.terminate(nil)
    }

    /// Only items without a tag get one, and nothing else about them changes.
    static func tag(_ ids: Set<String>, in context: ModelContext) throws -> Int {
        let items = try context.fetch(FetchDescriptor<Item>()).filter { ids.contains($0.catalogID ?? "") && $0.buyIn == .anywhere }
        items.forEach { $0.buyIn = .usa }
        try context.save()
        return items.count
    }
}
#endif
