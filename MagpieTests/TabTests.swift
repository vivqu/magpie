import AppKit
import SwiftData
import SwiftUI
import Testing
@testable import Magpie

/// Clicks on the tabs, in a window nobody sees.
@MainActor @Suite(.serialized) struct TabTests {
    private enum Tab: Double { case explore = 0.15, saved = 0.5, collection = 0.85 }

    /// It's left up: putting away the last window quits the app, and the tests still to come with it.
    /// What it remembers is its own, or a click here would change the real app's View.
    private func window(_ view: MainWindow, look: CollectionLook = .browse, sort: CollectionSort = .newest, in container: ModelContainer) async throws -> NSWindow {
        let name = "TabTests"
        let remembered = try #require(UserDefaults(suiteName: name))
        remembered.removePersistentDomain(forName: name)
        remembered.set(look.rawValue, forKey: "CollectionLook")
        remembered.set(sort.rawValue, forKey: "CollectionSort")
        let host = NSHostingView(rootView: view.modelContainer(container).defaultAppStorage(remembered))
        host.sceneBridgingOptions = .all
        let window = NSPanel(contentRect: NSRect(x: -6000, y: -6000, width: 1280, height: 700), styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        for _ in 0..<100 where (window.toolbar?.items.first?.view?.bounds.width ?? 0) < 100 { try await Task.sleep(for: .milliseconds(30)) }
        try await Task.sleep(for: .milliseconds(500))
        return window
    }

    private func click(_ tab: Tab, in window: NSWindow) async throws {
        let tabs = try #require(window.toolbar?.items.first?.view)
        let point = tabs.convert(NSPoint(x: tabs.bounds.width * tab.rawValue, y: tabs.bounds.midY), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                             windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        try await Task.sleep(for: .milliseconds(500))
    }

    private func picture(_ window: NSWindow) throws -> Data {
        let view = try #require(window.contentView)
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return try #require(bitmap.tiffRepresentation)
    }

    /// Waits for the window to look like this.
    private func looks(_ window: NSWindow, like expected: Data) async throws -> Bool {
        for _ in 0..<100 {
            if try picture(window) == expected { return true }
            try await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    /// Once nothing has changed for a while.
    private func settled(_ window: NSWindow) async throws -> Data {
        var (last, same) = (try picture(window), 0)
        while same < 6 {
            try await Task.sleep(for: .milliseconds(80))
            let next = try picture(window)
            (last, same) = (next, next == last ? same + 1 : 0)
        }
        return last
    }

    /// On Collection it goes back to Browse too. The sorting stays.
    @Test(arguments: [true, false]) func theSameTabAgainClearsItsFilters(isOwned: Bool) async throws {
        let container = try collectionForScreen()
        for (position, category) in ["Home", "Clothes", "Home"].enumerated() {
            let item = Item(position: position, name: "\(position)", brand: "Brand \(position)", category: category)
            (item.isOwned, item.dateBought) = (isOwned, Date(timeIntervalSince1970: Double(position) * 86_400))
            container.mainContext.insert(item)
        }
        try container.mainContext.save()
        let (screen, tab, other) = isOwned ? (MainWindow.Screen.collection, Tab.collection, Tab.saved) : (.saved, .saved, .collection)
        let everything = try await settled(try await window(MainWindow(startsOn: screen), sort: .oldest, in: container))
        let filtered = MainWindow(startsOn: screen, startsFiltered: (ItemFilter(category: "Clothes", buyIn: .anywhere), "Clothes"))
        let window = try await window(filtered, look: .byColor, sort: .oldest, in: container)
        let few = try await settled(window)
        #expect(few != everything)
        // Coming from another tab, they stay.
        try await click(other, in: window)
        try await click(tab, in: window)
        #expect(try await looks(window, like: few))
        try await click(tab, in: window)
        #expect(try await looks(window, like: everything))
    }

    @Test func exploreAgainGoesToTheTopAndKeepsItsOrder() async throws {
        let container = try collectionForScreen()
        for position in 0..<60 {
            let item = Item(position: position, name: "\(position)", category: "Home")
            container.mainContext.insert(item)
            let image = ItemImage(originalFile: "none-\(position)", order: 0)
            (image.shape, image.tileFit, image.nearColor) = (1, PhotoFit.spaced.rawValue, "#\(position % 2 == 0 ? "101B3D" : "D0B090")")
            item.images.append(image)
        }
        try container.mainContext.save()
        let window = try await window(MainWindow(startsOn: .explore), in: container)
        func scrolls(_ view: NSView) -> [NSScrollView] { [view as? NSScrollView].compactMap { $0 } + view.subviews.flatMap(scrolls) }
        let wall = try #require(window.contentView.flatMap { scrolls($0).first { ($0.documentView?.frame.height ?? 0) > 1500 } })
        let (top, start) = (wall.contentView.bounds.minY, try await settled(window))
        for _ in 0..<2 {
            wall.contentView.scroll(to: NSPoint(x: 0, y: top + 900))
            wall.reflectScrolledClipView(wall.contentView)
            try await Task.sleep(for: .milliseconds(300))
            #expect(wall.contentView.bounds.minY == top + 900)
            // Coming from another tab, it stays where it was.
            try await click(.saved, in: window)
            try await click(.explore, in: window)
            #expect(wall.contentView.bounds.minY == top + 900)
            // It scrolls up through the wall, and doesn't pass the top.
            var places: [CGFloat] = []
            let watch = Task { while !Task.isCancelled { places.append(wall.contentView.bounds.minY); try? await Task.sleep(for: .milliseconds(5)) } }
            try await click(.explore, in: window)
            for _ in 0..<100 where wall.contentView.bounds.minY != top { try await Task.sleep(for: .milliseconds(20)) }
            watch.cancel()
            #expect(wall.contentView.bounds.minY == top)
            #expect(places == places.sorted(by: >) && places.allSatisfy { $0 >= top } && places.contains { $0 > top && $0 < top + 900 })
            #expect(try await looks(window, like: start))
        }
    }

    @Test func scrollingStopsTheWayUp() async throws {
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
        let (wall, glider) = (Flipped(frame: NSRect(x: 0, y: 0, width: 200, height: 9000)), WallGlide.Glider(frame: NSRect(x: 0, y: 0, width: 200, height: 1)))
        wall.addSubview(glider)
        scroll.documentView = wall
        let window = NSPanel(contentRect: NSRect(x: -6000, y: -6000, width: 200, height: 200), styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = scroll
        window.orderBack(nil)
        func scrollTo(_ y: CGFloat) { scroll.contentView.scroll(to: NSPoint(x: 0, y: y)) }
        func place() -> CGFloat { scroll.contentView.bounds.minY }

        scrollTo(8000)
        glider.start(reduceMotion: true)
        #expect(place() == 0)

        scrollTo(8000)
        glider.start(reduceMotion: false)
        #expect(place() == 8000)
        for _ in 0..<200 where place() > 7000 { try await Task.sleep(for: .milliseconds(5)) }
        #expect(place() <= 7000 && place() > 0)
        let chosen = place() + 300
        scrollTo(chosen)
        try await Task.sleep(for: .milliseconds(700))
        #expect(place() == chosen)
    }

    private final class Flipped: NSView { override var isFlipped: Bool { true } }

    @Test func theWayUpIsShortAndGentle() {
        #expect(WallGlide.part(at: -1) == 0 && WallGlide.part(at: 0.5) == 0.5 && WallGlide.part(at: 2) == 1)
        #expect(WallGlide.part(at: 0.05) < 0.01 && WallGlide.part(at: 0.95) > 0.99)
        #expect(WallGlide.duration(distance: 10) < 0.31 && WallGlide.duration(distance: 100_000) == 0.5)
    }

    @Test func exploreIsEmptyWithOnlyOwnedThings() async throws {
        let (empty, owned) = (try collectionForScreen(), try collectionForScreen())
        let item = Item(position: 0, name: "Mug", category: "Home")
        item.isOwned = true
        owned.mainContext.insert(item)
        try owned.mainContext.save()
        let start = try await settled(try await window(MainWindow(startsOn: .explore), in: empty))
        #expect(try await looks(try await window(MainWindow(startsOn: .explore), in: owned), like: start))
    }
}
