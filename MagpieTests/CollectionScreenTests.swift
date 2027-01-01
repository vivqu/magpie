import AppKit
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

    @Test func filtersWorkTogether() throws {
        let container = try Storage.open(inMemory: true)
        func item(_ name: String, _ category: String, _ brand: String, _ color: String?) -> Item {
            let item = Item(position: 0, name: name, brand: brand, category: category)
            container.mainContext.insert(item)
            if let color {
                let image = ItemImage(originalFile: name, order: 0)
                image.nearColor = color
                item.images.append(image)
            }
            return item
        }
        let items = [item("coat", "Clothes", "Jo", "#101B3D"), item("shirt", "Clothes", "Ann", "#F7F7F9"), item("lamp", "Home", "Jo", "#F7F7F9"), item("photo", "Home", "Jo", "none")]
        func names(_ filter: CollectionFilter) -> [String] { items.filter(filter.includes).map(\.name) }
        #expect(names(CollectionFilter()).count == 4)
        #expect(names(CollectionFilter(category: "Clothes")) == ["coat", "shirt"])
        #expect(names(CollectionFilter(color: .white)) == ["shirt", "lamp"])
        #expect(names(CollectionFilter(color: .white, brand: "Jo")) == ["lamp"])
        #expect(names(CollectionFilter(category: "Clothes", color: .blue, brand: "Jo")) == ["coat"])
    }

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
