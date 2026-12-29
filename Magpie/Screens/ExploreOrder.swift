import Foundation

/// The order of the wall. It's shuffled only when the user pulls Explore down, and stays the same in between, also after
/// quitting. An item that's added or deleted leaves the others in their order.
nonisolated enum ExploreOrder {
    private static let key = "ExploreSeed"

    /// Nil until the first pull, when the wall has the collection's own order.
    static func seed(in defaults: UserDefaults = .standard) -> UInt64? { defaults.string(forKey: key).flatMap { UInt64($0) } }

    static func shuffle(in defaults: UserDefaults = .standard) -> UInt64 {
        var new = UInt64.random(in: .min ... .max)
        while new == seed(in: defaults) { new = .random(in: .min ... .max) }
        // As text, because a number this large doesn't fit in the settings.
        defaults.set(String(new), forKey: key)
        return new
    }

    /// `position` is the item's own place in the collection, which never changes and isn't shared.
    static func sorted<Element>(_ items: [Element], seed: UInt64?, position: (Element) -> Int) -> [Element] {
        guard let seed else { return items }
        return items.map { (item: $0, place: position($0)) }
            .map { (item: $0.item, place: $0.place, rank: rank($0.place, seed: seed)) }
            .sorted { ($0.rank, $0.place) < ($1.rank, $1.place) }
            .map(\.item)
    }

    /// SplitMix64. Swift's own hash changes at every launch.
    static func rank(_ position: Int, seed: UInt64) -> UInt64 {
        var z = seed &+ UInt64(bitPattern: Int64(position)) &* 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
