import Foundation

/// The words items are sorted into: categories, each with its types, in the person's own order.
public struct Categories: Equatable, Sendable {
    public struct Group: Codable, Equatable, Sendable {
        public var category: String
        public var types: [String]

        public init(category: String, types: [String] = []) { (self.category, self.types) = (category, types) }
    }

    /// Longer names are cut here.
    public static let longestName = 40

    public private(set) var groups: [Group] = []

    /// Every name is tidied, and the ones that are the same but for capitals become one.
    public init(_ groups: [Group]) { self = Categories(empty: ()).adding(groups) }

    private init(empty: Void) {}

    /// What every new collection starts with.
    public static let standard = Categories([
        Group(category: "Bags", types: ["Bags"]),
        Group(category: "Beauty", types: ["Hair", "Makeup", "Nails", "Perfume", "Skincare"]),
        Group(category: "Clothes", types: ["Athletics", "Dresses", "Jackets", "Knitwear", "Shirts", "Shorts", "Skirts", "Socks", "T-shirts", "Tights", "Trousers", "Underwear"]),
        Group(category: "Exercise", types: ["Equipment", "Supplements"]),
        Group(category: "Hobbies", types: ["Books", "Cookbooks", "Stationery"]),
        Group(category: "Home", types: ["Audio", "Clocks", "Decor", "Desk", "Furniture", "Household", "Kitchen", "Lamps", "Rugs"]),
        Group(category: "Jewelry", types: ["Bracelets", "Brooches", "Earrings", "Necklaces", "Rings"]),
        Group(category: "Misc", types: ["Umbrellas"]),
        Group(category: "Pets", types: ["Leashes"]),
        Group(category: "Shoes", types: ["Boots", "Heels", "Sandals", "Sneakers"]),
        Group(category: "Tech", types: ["Audio", "Gadgets"]),
    ])

    /// Adds what isn't here yet, at the end. What is here keeps its place and its spelling.
    public func adding(_ others: [Group]) -> Categories {
        var result = self
        for other in others {
            let name = Self.tidy(other.category)
            guard !name.isEmpty else { continue }
            let place = result.groups.firstIndex { Self.isSame($0.category, name) } ?? result.groups.endIndex
            if place == result.groups.endIndex { result.groups.append(Group(category: name)) }
            for type in other.types.map(Self.tidy) where !type.isEmpty && !result.groups[place].types.contains(where: { Self.isSame($0, type) }) {
                result.groups[place].types.append(type)
            }
        }
        return result
    }

    /// The category as it's spelled here. Nil when there's no such category.
    public func category(named name: String) -> String? { groups.first { Self.isSame($0.category, name) }?.category }

    /// The type as it's spelled here, whatever category it's in.
    func type(named name: String) -> String? { groups.flatMap(\.types).first { Self.isSame($0, name) } }

    private static func isSame(_ one: String, _ other: String) -> Bool { tidy(one).lowercased() == tidy(other).lowercased() }

    /// One line, without characters that can't be seen.
    private static func tidy(_ name: String) -> String {
        let seen = name.unicodeScalars.map { scalar -> Character in
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator: " "
            default: Character(scalar)
            }
        }
        return String(String(seen).split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(longestName))
            .trimmingCharacters(in: .whitespaces)
    }

    // MARK: The file

    /// Nil when it isn't a list of categories with their types.
    public init?(json: Data) {
        guard let groups = try? JSONDecoder().decode([Group].self, from: json) else { return nil }
        self.init(groups)
    }

    /// Laid out so it's easy to edit by hand.
    public var json: Data {
        func quoted(_ text: String) -> String {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .withoutEscapingSlashes
            return (try? encoder.encode(text)).map { String(decoding: $0, as: UTF8.self) } ?? "\"\""
        }
        let lines = groups.map { "  { \"category\": \(quoted($0.category)), \"types\": [\($0.types.map(quoted).joined(separator: ", "))] }" }
        return Data("[\n\(lines.joined(separator: ",\n"))\n]\n".utf8)
    }
}
