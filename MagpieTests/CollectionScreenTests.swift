import AppKit
import MagpieCore
import SwiftData
import SwiftUI
import Testing
@testable import Magpie

/// A view in a window nobody sees.
@MainActor func hidden(_ view: some View, size: CGSize, in container: ModelContainer) -> (host: NSView, window: NSWindow) {
    let host = NSHostingView(rootView: view.modelContainer(container).background(Theme.Colors.paper))
    host.frame = NSRect(origin: .zero, size: size)
    let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    return (host, window)
}

@MainActor @Suite struct CollectionScreenTests {
    private func day(_ text: String) -> Date { try! Date(text, strategy: .iso8601.year().month().day()) }

    @Test func theNewestBoughtOrAddedGoesFirst() throws {
        let container = try Storage.open(inMemory: true)
        func item(_ name: String, _ position: Int, bought: String? = nil, added: String? = nil) -> Item {
            let item = Item(position: position, name: name, category: "Home", dateAdded: added.map(day))
            item.dateBought = bought.map(day)
            container.mainContext.insert(item)
            return item
        }
        let items = [item("old", 0), item("older", 1), item("lamp", 2, added: "2026-03-01"), item("mug", 3, bought: "2024-01-01", added: "2026-12-01"),
                     item("rug", 4, bought: "2026-05-01")]
        #expect(CollectionScreen.newestFirst(items).map(\.name) == ["rug", "lamp", "mug", "old", "older"])
    }

    /// Things bought on the same day or for the same price, and ones where neither is known.
    private func bought(in container: ModelContainer) -> [Item] {
        func item(_ name: String, _ position: Int, category: String, bought: String? = nil, added: String? = nil, usd: Decimal? = nil, paid: Decimal? = nil) -> Item {
            let item = Item(position: position, name: name, category: category, dateAdded: added.map(day))
            (item.dateBought, item.isOwned) = (bought.map(day), true)
            container.mainContext.insert(item)
            if let paid { item.price = Price(PriceDetails(originalAmount: paid, originalCurrency: usd == paid ? "USD" : "GBP", usd: usd)) }
            return item
        }
        return [item("mug", 0, category: "Home", bought: "2024-01-01", usd: 20, paid: 20), item("gift", 1, category: "Home", bought: "2026-05-01"),
                // Fewer pounds than the lamp's dollars, but worth more.
                item("coat", 2, category: "Clothes", bought: "2025-03-01", usd: 130, paid: 100), item("lamp", 3, category: "Home", bought: "2026-05-01", usd: 120, paid: 120),
                item("hat", 4, category: "Clothes", added: "2026-12-01", usd: 20, paid: 20), item("rug", 5, category: "Home", added: "2026-11-01")]
    }

    @Test(arguments: [(CollectionSort.newest, ["gift", "lamp", "coat", "mug", "hat", "rug"]), (.oldest, ["mug", "coat", "gift", "lamp", "hat", "rug"]),
                      (.lowToHigh, ["hat", "mug", "lamp", "coat", "rug", "gift"]), (.highToLow, ["coat", "lamp", "hat", "mug", "rug", "gift"])])
    func sortsBothWays(sort: CollectionSort, expected: [String]) throws {
        let container = try Storage.open(inMemory: true)
        let items = bought(in: container)
        for given in [items, items.reversed(), Array(items[3...] + items[..<3])] { #expect(sort.sorted(given).map(\.name) == expected) }
        // The boxes stay where they are, and the things in them follow.
        let boxes = ItemGroup.byType(sort.sorted(items), splits: false)
        #expect(boxes.map(\.name) == ["Clothes", "Home"])
        for box in boxes { #expect(box.items.map(\.name) == expected.filter { name in box.items.contains { $0.name == name } }) }
    }

    @Test func colorBoxesKeepTheirOrder() throws {
        let container = try Storage.open(inMemory: true)
        let items = bought(in: container)
        for (item, color) in zip(items, ["#F7F7F9", "#141414", "#F7F7F9", "#141414", "#F7F7F9"]) {
            let image = ItemImage(originalFile: item.name, order: 0)
            image.nearColor = color
            item.images.append(image)
        }
        for (sort, white, black) in [(CollectionSort.newest, ["coat", "mug", "hat"], ["gift", "lamp"]), (.highToLow, ["coat", "hat", "mug"], ["lamp", "gift"])] {
            let boxes = ItemGroup.byColor(sort.sorted(items))
            #expect(boxes.map(\.name) == ["White", "Black", "Other"] && boxes.map { $0.items.map(\.name) } == [white, black, ["rug"]])
        }
    }

    @Test func sortLabels() { #expect(CollectionSort.allCases.map(\.label) == ["Newest first", "Oldest first", "Price, low to high", "Price, high to low"]) }

    /// Counts the ruled squares that have something in them.
    private func filled(_ host: NSView, columns: Int) throws -> Int {
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let scale = Double(bitmap.pixelsWide) / host.bounds.width
        let (cell, row) = (host.bounds.width / Double(columns), Theme.Size.squareHeight)
        let paper = bitmap.colorAt(x: Int(4 * scale), y: Int((Theme.Size.filterBar + 4) * scale))
        return (0..<Int((host.bounds.height - Theme.Size.filterBar) / row)).reduce(0) { total, y in
            total + (0..<columns).count { x in
                bitmap.colorAt(x: Int((Double(x) + 0.5) * cell * scale), y: Int((Theme.Size.filterBar + (Double(y) + 0.5) * row) * scale)) != paper
            }
        }
    }

    /// Six across at the usual size, and each thing only on its own tab.
    @Test func ownedThingsAreOnCollectionAndTheRestOnSaved() async throws {
        let container = try collectionForScreen()
        try importWithoutPhotos(into: container.mainContext)
        let items = try container.mainContext.fetch(FetchDescriptor<Item>(sortBy: [SortDescriptor(\.position)]))
        items.prefix(10).forEach { $0.isOwned = true }
        try container.mainContext.save()
        let (collection, first) = hidden(CollectionScreen(), size: CGSize(width: 1280, height: 748), in: container)
        let (wide, second) = hidden(CollectionScreen(), size: CGSize(width: 1610, height: 748), in: container)
        try await Task.sleep(for: .milliseconds(500))
        #expect(try filled(collection, columns: 6) == 10)
        #expect(try filled(wide, columns: 8) == 10)
        withExtendedLifetime((first, second)) {}

        let saved = try container.mainContext.fetch(FetchDescriptor<Item>(predicate: #Predicate { !$0.isOwned }))
        #expect(saved.count == 94)
    }
}
