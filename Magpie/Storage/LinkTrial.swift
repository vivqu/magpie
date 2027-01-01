#if DEBUG
import AppKit
import MagpieCore
import SwiftData

/// Adds a list of links the way the add screen does, and writes down what came back. For trying Maggie out:
/// `Magpie -CollectionFolder <empty folder> -TryLinks <file with one link per line>`
/// It only runs on another collection, never the real one.
@MainActor
enum LinkTrial {
    struct Row: Codable {
        var link, name, brand, price, category, type, buyIn, origin, quote, details, notice: String
        var photos, inputTokens, outputTokens: Int
        var dollars: Decimal
        var seconds: Double
    }

    private static let arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
    static var links: String? { Storage.otherFolder == nil ? nil : arguments["TryLinks"] as? String }

    static func run(_ list: String, in context: ModelContext) async {
        let links = ((try? String(contentsOfFile: list, encoding: .utf8)) ?? "").split(whereSeparator: \.isNewline).map(String.init)
        var rows: [Row] = []
        for link in links.prefix(10) {
            let found = Found()
            var reader = ShopReader.live
            let ask = reader.ask
            reader.ask = { page in
                let result = await ask(page)
                if case .success(let answer) = result { await found.set(answer) }
                return result
            }
            let (before, start) = (UsageLog.shared.usage(), Date.now)
            let draft = ItemDraft(newIn: context, link: link)
            draft.startReading(with: reader)
            await draft.finishReading()
            let after = UsageLog.shared.usage()
            let fields = draft.fields
            let spent = ClaudeUsage(inputTokens: after.inputTokens - before.inputTokens, outputTokens: after.outputTokens - before.outputTokens)
            let price = fields.price.map { [Prices.main($0), Prices.conversionNote($0)].compactMap { $0 }.joined(separator: ", ") }
            rows.append(Row(
                link: link, name: fields.name, brand: fields.brand, price: price ?? "", category: fields.category, type: fields.type,
                buyIn: fields.buyIn.rawValue, origin: await found.origin, quote: await found.quote, details: fields.details, notice: draft.message,
                photos: fields.photos.count, inputTokens: spent.inputTokens, outputTokens: spent.outputTokens, dollars: spent.dollars,
                seconds: Date.now.timeIntervalSince(start)))
            if fields.name.isEmpty { draft.discard() } else { _ = draft.save() }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            try? encoder.encode(rows).write(to: Storage.folder.appending(path: "trial.json"))
        }
        NSApp.terminate(nil)
    }

    private actor Found {
        var (origin, quote) = ("", "")
        func set(_ answer: Maggie.Answer) { (origin, quote) = (answer.origin?.rawValue ?? "", answer.buyInQuote ?? "") }
    }
}
#endif
