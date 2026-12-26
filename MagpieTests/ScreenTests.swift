import AppKit
import MagpieCore
import SwiftData
import SwiftUI
import Testing
@testable import Magpie

/// Draws the real All screen, tall enough to show every row, and counts the cells in the picture.
@MainActor @Suite struct ScreenTests {
    @Test(arguments: [
        (ItemFilter(), 104),
        (ItemFilter(category: "Clothes"), 39),
        (ItemFilter(price: .under50), 24),
        (ItemFilter(price: .from500, priceOrder: .highToLow), 10),
        (ItemFilter(buyIn: .uk), 8),
        (ItemFilter(buyIn: .europe), 5),
    ])
    func allScreenDrawsEveryMatch(filter: ItemFilter, expected: Int) async throws {
        let container = try Storage.open(inMemory: true)
        _ = try CatalogImporter.importBundledCatalog(into: container.mainContext)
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
