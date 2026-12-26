import AppKit
import MagpieCore
import SwiftData
import SwiftUI
import Testing
@testable import Magpie

/// Draws the real All screen, tall enough to show every row, and counts the cells in the picture.
@MainActor @Suite struct ScreenTests {
    @Test func clearingTheFiltersKeepsTheSorting() {
        let filter = ItemFilter(category: "Home", price: .under50, priceOrder: .highToLow, buyIn: .uk)
        #expect(filter.cleared == ItemFilter(priceOrder: .highToLow))
    }

    @Test(arguments: [
        (ItemFilter(), 104),
        (ItemFilter(category: "Clothes"), 39),
        (ItemFilter(price: .under50), 22),
        (ItemFilter(price: .from500, priceOrder: .highToLow), 10),
        (ItemFilter(buyIn: .uk), 8),
        (ItemFilter(buyIn: .europe), 5),
    ])
    func allScreenDrawsEveryMatch(filter: ItemFilter, expected: Int) async throws {
        let container = try Storage.open(inMemory: true)
        try importWithoutPhotos(into: container.mainContext)
        let view = NSHostingView(rootView: AllScreen(filter: filter).modelContainer(container).background(Theme.Colors.paper))
        view.frame = NSRect(x: 0, y: 0, width: Theme.Size.window.width, height: 6200)
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        try await Task.sleep(for: .milliseconds(500))
        view.layoutSubtreeIfNeeded()

        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        #expect(try count(in: bitmap) == expected)
    }

    /// Looks for the placeholder's gray in every place a cell can be.
    private func count(in bitmap: NSBitmapImageRep) throws -> Int {
        let scale = Double(bitmap.pixelsWide) / Theme.Size.window.width
        let cellWidth = Theme.Size.window.width / 5
        var found = 0
        for row in 0..<21 {
            for column in 0..<5 {
                // Beside the center, clear of the crossed lines.
                let x = (Double(column) + 0.5) * cellWidth + 40
                let y = Theme.Size.filterBar + (Double(row) + 0.5) * Theme.Size.cellHeight
                let color = try #require(bitmap.colorAt(x: Int(x * scale), y: Int(y * scale))?.usingColorSpace(.sRGB))
                if color.alphaComponent > 0.9, color.redComponent < 0.98, color.redComponent > 0.9 { found += 1 }
            }
        }
        return found
    }
}

/// Follows the lines between columns down the real All screen, wherever it's scrolled to.
@MainActor @Suite struct ColumnLineTests {
    @MainActor private struct Screen {
        let view: NSView
        let window: NSWindow
        let scroll: NSScrollView

        /// The rows of pixels, from the filter bar down, where each expected line is missing.
        func gaps(at offset: CGFloat, columns: Int, lines: Int, to bottom: CGFloat? = nil) throws -> [Int] {
            scroll.contentView.scroll(to: CGPoint(x: 0, y: offset))
            view.layoutSubtreeIfNeeded()
            let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let scale = Double(bitmap.pixelsWide) / view.bounds.width
            let end = Int((bottom ?? view.bounds.height) * scale)
            return (1..<columns).map { line in
                let x = Double(line) * view.bounds.width / Double(columns) * scale
                return (Int(Theme.Size.filterBar * scale)..<end).count { y in
                    !(Int(x) - 3...Int(x) + 1).contains { isInk(bitmap, $0, y) }
                }
            }.prefix(lines) + []
        }

        private func isInk(_ bitmap: NSBitmapImageRep, _ x: Int, _ y: Int) -> Bool {
            guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return false }
            return color.alphaComponent > 0.4 && color.redComponent < 0.6
        }
    }

    private func screen(_ filter: ItemFilter, width: CGFloat, in container: ModelContainer) async throws -> Screen {
        try importWithoutPhotos(into: container.mainContext)
        let view = NSHostingView(rootView: AllScreen(filter: filter).modelContainer(container).background(Theme.Colors.paper))
        view.frame = NSRect(x: 0, y: 0, width: width, height: 748)
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        try await Task.sleep(for: .milliseconds(400))
        view.layoutSubtreeIfNeeded()
        func find(_ view: NSView) -> NSScrollView? { (view as? NSScrollView) ?? view.subviews.lazy.compactMap(find).first }
        return Screen(view: view, window: window, scroll: try #require(find(view)))
    }

    @Test(arguments: [900.0, 1280, 1301, 1733]) func linesReachTheFilterBar(width: Double) async throws {
        let container = try Storage.open(inMemory: true)
        let screen = try await screen(ItemFilter(), width: width, in: container)
        let columns = Int(width / Theme.Size.minimumCellWidth)
        let bottom = screen.scroll.documentView!.frame.height - screen.scroll.contentView.bounds.height
        let none = Array(repeating: 0, count: columns - 1)
        #expect(try screen.gaps(at: 0, columns: columns, lines: columns - 1) == none)
        // As when bouncing past the top.
        #expect(try screen.gaps(at: -14, columns: columns, lines: columns - 1) == none)
        #expect(try screen.gaps(at: -120, columns: columns, lines: columns - 1) == none)
        #expect(try screen.gaps(at: 1_000, columns: columns, lines: columns - 1) == none)
        // Past the bottom, the lines go on under the cells of the last row.
        let last = min(104 % columns == 0 ? columns : 104 % columns, columns - 1)
        #expect(try screen.gaps(at: bottom + 60, columns: columns, lines: last) == Array(repeating: 0, count: last))
    }

    /// Two boxes in a single row: a line after each, down to the end of the row and no further.
    @Test func aShortRowHasLinesOnlyBesideItsCells() async throws {
        let container = try Storage.open(inMemory: true)
        let screen = try await screen(ItemFilter(category: "Bags"), width: 1280, in: container)
        let end = Theme.Size.filterBar + Theme.Size.cellHeight
        #expect(try screen.gaps(at: 0, columns: 5, lines: 2, to: end) == [0, 0])
        #expect(try screen.gaps(at: -30, columns: 5, lines: 2, to: end) == [0, 0])
        let all = try screen.gaps(at: -30, columns: 5, lines: 4)
        #expect(all[0] > 300 && all[1] > 300)
        // Only the row's own bottom edge doesn't reach the empty columns.
        #expect(all[2] > 600 && all[3] > 600)
    }
}
