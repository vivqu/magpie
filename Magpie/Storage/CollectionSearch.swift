import Foundation
import MagpieCore

/// Search over the whole collection, for the line that Command-F opens.
enum CollectionSearch {
    struct Result {
        let item: Item
        /// Where the match is, when the title and brand don't show it.
        let note: Note?
    }

    struct Note: Equatable {
        let label: String
        /// The text around the match.
        let text: String
        /// The parts of the text that were searched for.
        let matches: [Range<String.Index>]

        /// "Notes: Buy **gold**, not silver", as the grid shows it.
        var styled: AttributedString {
            var styled = AttributedString(text)
            for match in matches {
                if let range = Range(match, in: styled) { styled[range].inlinePresentationIntent = .stronglyEmphasized }
            }
            return AttributedString(label + ": ") + styled
        }
    }

    private struct Field {
        /// Title, then brand, category and type, then the rest.
        let group: Int
        /// Nil for what the grid already shows.
        let label: String?
        let text: String
    }

    private static func fields(of item: Item) -> [Field] {
        [
            Field(group: 0, label: nil, text: item.name),
            Field(group: 1, label: nil, text: item.brand),
            Field(group: 1, label: "Type", text: item.type),
            Field(group: 1, label: "Category", text: item.category),
            Field(group: 2, label: "Description", text: item.details),
            Field(group: 2, label: "Notes", text: item.notes),
            Field(group: 2, label: "Recommended by", text: item.recommendedBy),
            Field(group: 2, label: "Buy in", text: item.buyIn == .anywhere ? "" : item.buyIn.label),
            Field(group: 2, label: "Shop", text: item.url.flatMap(WebLink.siteName) ?? ""),
        ].filter { !$0.text.isEmpty }
    }

    /// Items with every typed word somewhere, title matches first, and otherwise in the order given. Everything when nothing's typed.
    static func results(for text: String, in items: [Item]) -> [Result] {
        let words = plain(text).split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return items.map { Result(item: $0, note: nil) } }
        var groups: [[Result]] = [[], [], []]
        for item in items {
            let fields = fields(of: item)
            // For each word, the first field that has it.
            let found = words.map { word in fields.first { range(of: word, in: plain($0.text)) != nil } }
            guard !found.contains(where: { $0 == nil }) else { continue }
            let hidden = found.compactMap { $0 }.first { $0.label != nil }
            groups[found.compactMap { $0?.group }.max() ?? 0].append(Result(item: item, note: hidden.map { note(for: words, in: $0) }))
        }
        return groups.flatMap { $0 }
    }

    /// One character for one, so places in it are places in the original.
    private static func plain(_ text: String) -> String { String(text.map { $0 == "’" || $0 == "‘" ? "'" : $0.isNewline ? " " : $0 }) }

    private static func range(of word: String, in text: String, from start: String.Index? = nil) -> Range<String.Index>? {
        text.range(of: word, options: [.caseInsensitive, .diacriticInsensitive], range: (start ?? text.startIndex)..<text.endIndex)
    }

    /// How much is kept before the match, so it's never past the two lines there's room for.
    private static let lead = 24

    private static func note(for words: [String], in field: Field) -> Note {
        var text = plain(field.text)
        if let first = words.compactMap({ range(of: $0, in: text)?.lowerBound }).min(), text.distance(from: text.startIndex, to: first) > lead {
            let cut = text.index(first, offsetBy: -lead)
            // Starts with a whole word.
            let start = text[cut..<first].firstIndex(where: \.isWhitespace).map { text.index(after: $0) } ?? cut
            text = "…" + text[start...]
        }
        var matches: [Range<String.Index>] = []
        for word in words {
            var start = text.startIndex
            while let match = range(of: word, in: text, from: start), !match.isEmpty {
                matches.append(match)
                start = match.upperBound
            }
        }
        return Note(label: field.label ?? "", text: text, matches: matches.sorted { $0.lowerBound < $1.lowerBound })
    }
}
