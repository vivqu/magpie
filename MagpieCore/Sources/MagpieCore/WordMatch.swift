import Foundation

/// One typed word, ready to compare.
public struct SearchWord: Sendable {
    let typed: String
    /// Only its letters and numbers, so "t-shirt" and "tshirt" are the same.
    public let key: String
    let stems: Set<String>

    public init(_ word: some StringProtocol) {
        typed = Words.fold(word)
        key = typed.filter { $0.isLetter || $0.isNumber }
        stems = Words.stems(key)
    }

    public static func words(in text: String) -> [SearchWord] { text.split(whereSeparator: \.isWhitespace).map(SearchWord.init) }

    /// How many letters can be wrong.
    var allowedTypos: Int { key.contains(where: \.isNumber) || key.count < 5 ? 0 : key.count < 9 ? 1 : 2 }

    /// Whether this is the other word with a slip or two in it.
    public func isSlip(of other: String) -> Bool {
        let allowed = allowedTypos
        guard allowed > 0, other.utf8.first == key.utf8.first, other.count >= key.count - allowed else { return false }
        // Its beginning too, so a slip doesn't matter while the rest is still being typed.
        return Words.distance(key, other) <= allowed || Words.distance(key, String(other.prefix(key.count))) <= allowed
    }
}

/// Text to search in, with the slow part done once.
public struct SearchText: Sendable {
    private struct Word: Sendable {
        let key: String
        /// The places of its characters in the text.
        let range: Range<Int>
        /// Joined from parts, such as the "tshirt" in "T-shirt". Its parts are words of their own too.
        let isJoined: Bool
    }

    private let folded: String
    private let words: [Word]
    /// Every word in it, once.
    public let keys: Set<String>
    private let stems: Set<String>

    public init(_ text: String) {
        // One character for one, so places in it are places in the text.
        let characters = text.map { Words.fold($0) }
        folded = characters.joined()
        var words: [Word] = []
        // Words that touch, or have only a hyphen or an apostrophe between them, are also joined into one.
        var run: [Word] = []
        func endRun() {
            if run.count > 1 { words.append(Word(key: run.map(\.key).joined(), range: run[0].range.lowerBound..<run[run.count - 1].range.upperBound, isJoined: true)) }
            run = []
        }
        var place = 0
        while place < characters.count {
            guard Words.isPart(characters[place]) else {
                let joins = ["-", "'", "‑"].contains(characters[place])
                // "T shirt" is a T-shirt.
                let isAfterOneLetter = characters[place] == " " && run.count == 1 && run[0].key.count == 1
                if !joins && !isAfterOneLetter { endRun() }
                place += 1
                continue
            }
            let start = place
            while place < characters.count, Words.isPart(characters[place]) { place += 1 }
            let word = Word(key: characters[start..<place].joined(), range: start..<place, isJoined: false)
            words.append(word)
            run.append(word)
        }
        endRun()
        self.words = words
        keys = Set(words.map(\.key))
        stems = words.reduce(into: []) { $0.formUnion(Words.stems($1.key)) }
    }

    /// The word is in the text, even inside another word, or it's there as a singular or plural.
    public func has(_ word: SearchWord) -> Bool {
        if (folded as NSString).range(of: word.typed, options: .literal).location != NSNotFound { return true }
        guard !word.key.isEmpty else { return false }
        return !stems.isDisjoint(with: word.stems) || words.contains { $0.isJoined && $0.key.hasPrefix(word.key) }
    }

    /// The places of the characters that match, in order and apart. The text's own characters are counted, as in `Array(text)`.
    public func places(of searched: [SearchWord]) -> [Range<Int>] {
        var found: [Range<Int>] = []
        let characters = Array(folded)
        for word in searched {
            let typed = Array(word.typed)
            var exact: [Range<Int>] = []
            var start = 0
            while !typed.isEmpty, start + typed.count <= characters.count {
                if characters[start] == typed[0], characters[start..<start + typed.count].elementsEqual(typed) {
                    exact.append(start..<start + typed.count)
                    start += typed.count
                } else { start += 1 }
            }
            var others = words.filter { !word.key.isEmpty && (!Words.stems($0.key).isDisjoint(with: word.stems) || ($0.isJoined && $0.key.hasPrefix(word.key))) }
            if exact.isEmpty, others.isEmpty { others = words.filter { word.isSlip(of: $0.key) } }
            found += exact + others.map(\.range)
        }
        return found.sorted { $0.lowerBound < $1.lowerBound }.reduce(into: []) { apart, next in
            if let last = apart.last, next.lowerBound < last.upperBound {
                apart[apart.count - 1] = last.lowerBound..<max(last.upperBound, next.upperBound)
            } else { apart.append(next) }
        }
    }
}

enum Words {
    static func fold(_ text: some StringProtocol) -> String { text.map { fold($0) }.joined() }

    /// Lowercase, without its accent. Always one character.
    static func fold(_ character: Character) -> String {
        if character == "’" || character == "‘" { return "'" }
        if character.isNewline { return " " }
        if character.isASCII { return character.lowercased() }
        let plain = String(character).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return plain.count == 1 ? plain : String(character)
    }

    static func isPart(_ character: String) -> Bool { character.first.map { $0.isLetter || $0.isNumber } ?? false }

    /// The word, and what it could be the plural of.
    static func stems(_ word: String) -> Set<String> {
        guard word.count > 3, word.hasSuffix("s"), !word.hasSuffix("ss") else { return [word] }
        var stems: Set = [word, String(word.dropLast())]
        if word.hasSuffix("ies") { stems.insert(word.dropLast(3) + "y") }
        if ["ses", "xes", "zes", "ches", "shes"].contains(where: word.hasSuffix) { stems.insert(String(word.dropLast(2))) }
        return stems
    }

    /// Letters added, left out, changed or swapped with their neighbour.
    static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        var before: [Int] = [], last = Array(0...b.count)
        for i in a.indices {
            var row = [i + 1]
            for j in b.indices {
                var best = min(last[j + 1] + 1, row[j] + 1, last[j] + (a[i] == b[j] ? 0 : 1))
                if i > 0, j > 0, a[i] == b[j - 1], a[i - 1] == b[j] { best = min(best, before[j - 1] + 1) }
                row.append(best)
            }
            (before, last) = (last, row)
        }
        return last[b.count]
    }
}
