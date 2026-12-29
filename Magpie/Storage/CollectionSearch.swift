import AppKit
import MagpieCore

/// Search over the whole collection, for the line that Command-F opens.
@MainActor enum CollectionSearch {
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

    @MainActor private struct Field {
        /// Title, then brand, category and type, then the rest.
        let group: Int
        /// Nil for what the grid already shows.
        let label: String?
        let text: String
        let words: SearchText

        init(group: Int, label: String?, text: String) {
            (self.group, self.label, self.text, words) = (group, label, text, TypedSearch.prepared(text))
        }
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
        guard !text.allSatisfy(\.isWhitespace) else { return items.map { Result(item: $0, note: nil) } }
        let fields = items.map(fields)
        let search = TypedSearch(text, in: fields.map { $0.map(\.words) })
        var groups: [[Result]] = [[], [], []]
        for (item, fields) in zip(items, fields) {
            // For each word, the first field that has it.
            let found = search.words.map { word in fields.first { search.has(word, in: $0.words) } }
            guard !found.contains(where: { $0 == nil }) else { continue }
            let hidden = found.compactMap { $0 }.first { $0.label != nil }
            groups[found.compactMap { $0?.group }.max() ?? 0].append(Result(item: item, note: hidden.map { note(for: search.words, in: $0) }))
        }
        return groups.flatMap { $0 }
    }

    /// How much is kept before the match, so it's never past the two lines there's room for.
    private static let lead = 24

    private static func note(for words: [SearchWord], in field: Field) -> Note {
        // One character for one, so places in it are places in the original.
        var characters = field.text.map { $0 == "’" || $0 == "‘" ? "'" : $0.isNewline ? " " : $0 }
        var places = field.words.places(of: words)
        if let first = places.first?.lowerBound, first > lead {
            // Starts with a whole word.
            let start = characters[(first - lead)..<first].firstIndex(where: \.isWhitespace).map { $0 + 1 } ?? first - lead
            characters = ["…"] + characters[start...]
            places = places.map { ($0.lowerBound - start + 1)..<($0.upperBound - start + 1) }
        }
        let text = String(characters)
        return Note(label: field.label ?? "", text: text, matches: places.map {
            text.index(text.startIndex, offsetBy: $0.lowerBound)..<text.index(text.startIndex, offsetBy: $0.upperBound)
        })
    }
}

/// The words the user typed. Singulars and plurals count as the same, and so do small slips, but only in a word that's nowhere as typed.
@MainActor struct TypedSearch {
    let words: [SearchWord]
    /// For a word that's nowhere as typed, the words it could be.
    private let slips: [String: Set<String>]

    init(_ text: String, in texts: [[SearchText]]) {
        words = SearchWord.words(in: text)
        // A real word that isn't here has no match, so "skirt" never finds the shirts.
        let missing = words.filter { word in !texts.contains { $0.contains { $0.has(word) } } && !Self.isRealWord(word.key) }
        let known = missing.isEmpty ? [] : texts.reduce(into: Set<String>()) { known, texts in texts.forEach { known.formUnion($0.keys) } }
        slips = Dictionary(missing.map { ($0.key, known.filter($0.isSlip)) }, uniquingKeysWith: { first, _ in first })
    }

    func has(_ word: SearchWord, in text: SearchText) -> Bool {
        slips[word.key].map { !text.keys.isDisjoint(with: $0) } ?? text.has(word)
    }

    /// Kept, since the same texts are searched again with every letter typed.
    private static var texts: [String: SearchText] = [:]

    static func prepared(_ text: String) -> SearchText {
        if let known = texts[text] { return known }
        if texts.count > 20_000 { texts = [:] }
        let new = SearchText(text)
        texts[text] = new
        return new
    }

    /// Asks the Mac's own dictionary.
    static func isRealWord(_ word: String) -> Bool {
        NSSpellChecker.shared.checkSpelling(of: word, startingAt: 0, language: "en", wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound
    }
}
