import AppKit
import SwiftData
import SwiftUI
import Testing
@testable import Magpie

/// One at a time, because SwiftUI's text fields share one editor between all windows.
@MainActor @Suite(.serialized) struct SearchBarTests {
    @Observable final class Search { var text: String? }

    private struct Page: View {
        @Bindable var search: Search
        var body: some View {
            SavedScreen(search: search.text == nil ? nil : ListSearch(text: Binding { search.text ?? "" } set: { search.text = $0 })).background(Theme.Colors.paper)
        }
    }

    /// Whether anything can be found, and with it Command-F, Control-F and Edit > Find.
    @Test func searchIsOnSavedAndCollection() {
        #expect(MainWindow.canSearch(on: .saved, hasForm: false) && MainWindow.canSearch(on: .collection, hasForm: false))
        #expect(!MainWindow.canSearch(on: .explore, hasForm: false) && !MainWindow.canSearch(on: .add, hasForm: false))
        #expect(!MainWindow.canSearch(on: .saved, hasForm: true))
    }

    @Test(arguments: [900.0, 1280]) func openingAndClosingSearchMovesNothing(width: Double) async throws {
        let container = try collectionForScreen()
        try importWithoutPhotos(into: container.mainContext)
        let search = Search()
        let view = NSHostingView(rootView: Page(search: search).modelContainer(container))
        view.frame = NSRect(x: 0, y: 0, width: width, height: 700)
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view

        func grids(_ view: NSView) -> [NSScrollView] { ((view as? NSScrollView).map { [$0] } ?? []) + view.subviews.flatMap(grids) }
        func top(_ grid: NSScrollView) -> CGFloat { view.bounds.height - grid.convert(grid.bounds, to: nil).maxY }
        func settle(_ text: String?) async throws {
            search.text = text
            try await Task.sleep(for: .milliseconds(300))
            view.layoutSubtreeIfNeeded()
        }
        /// The picture of everything under the bar.
        func picture() throws -> Data {
            let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let skipped = bitmap.bytesPerRow * Int(Theme.Size.filterBar * Double(bitmap.pixelsHigh) / view.bounds.height)
            return Data(bytes: try #require(bitmap.bitmapData) + skipped, count: bitmap.bytesPerRow * bitmap.pixelsHigh - skipped)
        }
        /// The row of pixels where the line under the bar is.
        func line() throws -> Int? {
            let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let scale = Double(bitmap.pixelsWide) / view.bounds.width
            // In the left margin, where there's no text.
            return (0..<Int(60 * scale)).first { y in (bitmap.colorAt(x: Int(5 * scale), y: y)?.usingColorSpace(.sRGB)?.redComponent ?? 1) < 0.5 }
        }

        try await settle(nil)
        let grid = try #require(grids(view).first)
        let unscrolled = try picture()
        grid.contentView.scroll(to: CGPoint(x: 0, y: 1234))
        try await settle(nil)
        let (closedLine, frame, place) = (try line(), grid.convert(grid.bounds, to: nil), grid.contentView.bounds.origin.y)
        let scrolled = try picture()
        #expect(scrolled != unscrolled)
        #expect(top(grid) == Theme.Size.filterBar && place == 1234 && closedLine != nil)

        try await settle("")
        #expect(grids(view).count == 1 && grids(view).first === grid)
        #expect(try line() == closedLine && grid.convert(grid.bounds, to: nil) == frame && grid.contentView.bounds.origin.y == place)
        #expect(try picture() == scrolled)

        for text in ["earrings", "a long search that goes on and on, well past the end of the bar and out of sight on any window, however wide it might be"] {
            try await settle(text)
            #expect(try line() == closedLine && grids(view).allSatisfy { top($0) == Theme.Size.filterBar })
        }
        try await settle(nil)
        #expect(grids(view).count == 1 && grids(view).first === grid)
        #expect(try line() == closedLine && grid.convert(grid.bounds, to: nil) == frame && grid.contentView.bounds.origin.y == place)
        #expect(try picture() == scrolled)
    }

    /// Command-F and Control-F, in a window nobody sees. The keys go straight to that window, never through the Mac.
    private func press(_ window: NSWindow, _ flags: NSEvent.ModifierFlags) throws -> Bool {
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                                  characters: flags == .control ? "\u{6}" : "f", charactersIgnoringModifiers: "f", isARepeat: false, keyCode: 3))
        return window.performKeyEquivalent(with: event)
    }

    @Test(arguments: [MainWindow.Screen.saved, .collection]) func findAlwaysPutsTheCursorInTheField(screen: MainWindow.Screen) async throws {
        let container = try collectionForScreen()
        try importWithoutPhotos(into: container.mainContext)
        if screen == .collection { try container.mainContext.fetch(FetchDescriptor<Item>()).forEach { $0.isOwned = true } }
        try container.mainContext.save()
        let view = NSHostingView(rootView: MainWindow(startsOn: screen).modelContainer(container))
        view.frame = NSRect(x: 0, y: 0, width: 1280, height: 700)
        let window = NSPanel(contentRect: NSRect(x: -6000, y: -6000, width: 1280, height: 700), styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.orderBack(nil)
        // It's left up, out of sight. Putting away the last window quits the app, and the tests still to come with it.

        func fields(_ view: NSView) -> [NSTextField] { ((view as? NSTextField).map { [$0] } ?? []).filter(\.isEditable) + view.subviews.flatMap(fields) }
        func wait(_ isDone: () -> Bool) async throws {
            for _ in 0..<100 where !isDone() { try await Task.sleep(for: .milliseconds(30)) }
        }
        func editor() -> NSText? { fields(view).first?.currentEditor() }
        try await wait { view.subviews.count > 1 }
        try await Task.sleep(for: .milliseconds(500))
        #expect(fields(view).isEmpty)

        #expect(try press(window, .control))
        try await wait { editor() != nil }
        try #require(editor() != nil && window.firstResponder === editor())

        // Open already, with the keyboard somewhere else: back in the field, with what was typed selected.
        editor()?.insertText("boots")
        try await Task.sleep(for: .milliseconds(300))
        #expect(fields(view).first?.stringValue == "boots" && editor()?.selectedRange.length == 0)
        window.makeFirstResponder(nil)
        #expect(editor() == nil)
        #expect(try press(window, .control))
        try await wait { editor()?.selectedRange.length == 5 }
        #expect(editor()?.selectedRange == NSRange(location: 0, length: 5))

        // And with the cursor in it. It doesn't close, and typing goes on without being selected again.
        editor()?.selectedRange = NSRange(location: 5, length: 0)
        #expect(try press(window, .control))
        try await wait { editor()?.selectedRange.length == 5 }
        #expect(editor()?.selectedRange.length == 5)
        editor()?.insertText("s")
        try await Task.sleep(for: .milliseconds(300))
        #expect(fields(view).first?.stringValue == "s" && editor()?.selectedRange == NSRange(location: 1, length: 0))
    }
}
