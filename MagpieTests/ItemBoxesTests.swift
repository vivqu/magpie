import CoreGraphics
import Foundation
import SwiftData
import Testing
@testable import Magpie

@MainActor @Suite struct ItemBoxesTests {
    /// Made-up boxes of all sizes, the same ones every time.
    private func boxes(_ seed: Int) -> [[CGFloat]] {
        var number = UInt64(seed + 1)
        func next(_ limit: Int) -> Int {
            number = number &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((number >> 33) % UInt64(limit))
        }
        return (0..<(1 + next(14))).map { _ in (0..<(1 + next(seed.isMultiple(of: 5) ? 40 : 9))).map { _ in BoxPacking.shape(0.3 + Double(next(30)) / 10) } }
    }

    @Test(arguments: [900.0, 1280, 1728, 2560]) func rowsFillTheWidthAndKeepEverythingInOrder(width: Double) {
        for seed in 0..<200 {
            let boxes = boxes(seed)
            let rows = BoxPacking.rows(boxes, width: width)
            #expect(rows.flatMap { $0.boxes.map(\.index) } == Array(boxes.indices))
            for row in rows {
                #expect(abs(row.boxes.reduce(0) { $0 + $1.width } - width) < 0.01)
                #expect(row.picture <= BoxPacking.most + 0.01 && row.picture >= BoxPacking.least - 0.01)
                for box in row.boxes {
                    #expect(box.lines.flatMap(Array.init) == Array(boxes[box.index].indices))
                    for line in box.lines {
                        let used = boxes[box.index][line].reduce(0) { $0 + $1 * row.picture } + BoxPacking.gap * CGFloat(line.count - 1) + 2 * BoxPacking.edge
                        #expect(used <= box.width + 0.01)
                    }
                    let lines = CGFloat(box.lines.count)
                    #expect(abs(lines * row.picture + (lines - 1) * BoxPacking.gap + 2 * BoxPacking.edge - row.height) < 0.01)
                }
            }
        }
        #expect(BoxPacking.rows([], width: width).isEmpty && BoxPacking.rows([[1]], width: 0).isEmpty)
    }

    @Test func boxesThatTouchNeverShareAShade() {
        for seed in 0..<200 {
            let boxes = boxes(seed)
            let rows = BoxPacking.rows(boxes, width: 1280)
            let shades = BoxPacking.shades(rows, names: boxes.indices.map { "Box \($0)" }, colors: boxes.map { _ in nil })
            #expect(shades.count == boxes.count)
            for row in rows { for (a, b) in zip(row.boxes, row.boxes.dropFirst()) { #expect(shades[a.index] != shades[b.index]) } }
            for (upper, lower) in zip(rows, rows.dropFirst()) {
                var top: CGFloat = 0
                for above in upper.boxes {
                    var left: CGFloat = 0
                    for below in lower.boxes {
                        if min(top + above.width, left + below.width) - max(top, left) > 1 { #expect(shades[above.index] != shades[below.index]) }
                        left += below.width
                    }
                    top += above.width
                }
            }
        }
    }

    @Test func bigCategoriesAreSplitByType() throws {
        let container = try Storage.open(inMemory: true)
        func items(_ category: String, _ types: [String]) -> [Item] {
            types.map { type in
                let item = Item(position: 0, name: type, category: category, type: type)
                container.mainContext.insert(item)
                return item
            }
        }
        let home = items("Home", Array(repeating: "Lamps", count: 4) + Array(repeating: "Rugs", count: 4))
        let clothes = items("Clothes", Array(repeating: "Shirts", count: 5) + Array(repeating: "", count: 1) + Array(repeating: "Coats", count: 3))
        func names(_ items: [Item], splits: Bool = false) -> [String] { ItemGroup.byType(items, splits: splits).map { "\($0.name) \($0.items.count)" } }
        #expect(names(home + clothes + items("", [""])) == ["Clothes, Coats 3", "Clothes, Shirts 5", "Clothes, other 1", "Home 8", "No category 1"])
        #expect(names(home, splits: true) == ["Home, Lamps 4", "Home, Rugs 4"])
        #expect(names(items("Toys", ["", ""]), splits: true) == ["Toys 2"])
    }

    @Test func colorsThatCouldGoEitherWay() throws {
        let expected: [(UInt32, ColorGroup)] = [
            (0xF2F2F2, .white), (0xC9C9C7, .white), (0xE8E8EE, .white), (0xA8A8A8, .gray), (0x6A6C64, .gray), (0x141414, .black), (0x2C2C2C, .black),
            (0xE6DAC6, .cream), (0xD8BCA4, .cream), (0xF49CB4, .cream), (0xBA8A7A, .cream),
            // Gold, from strong to pale, and orange.
            (0xC89030, .yellow), (0xC8AE78, .yellow), (0xCCB292, .yellow), (0xD08018, .yellow), (0xEAB498, .yellow),
            (0xB02020, .red), (0x602A3C, .red),
            // Olive and wood are browns.
            (0x6C4E20, .brown), (0x302D1E, .brown), (0x78523A, .brown), (0xAC8A60, .brown),
            (0xA6A48A, .green), (0x284830, .green), (0xAEB8AC, .green),
            // Navy, also when it's nearly black.
            (0x223050, .blue), (0x1C1B2C, .blue), (0x121222, .blue), (0x96B0D6, .blue),
            (0x7A50A0, .purple), (0xB49CD8, .purple),
        ]
        for (hex, group) in expected { #expect(ColorGroup(ProductColor(hex: hex)) == group, "#\(String(hex, radix: 16))") }
    }

    @Test func clearSpaceAroundACutoutIsLeftOut() throws {
        func picture(_ info: CGImageAlphaInfo) throws -> CGImage {
            let context = try #require(CGContext(data: nil, width: 400, height: 200, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info.rawValue))
            context.setFillColor(CGColor(red: 0.5, green: 0.2, blue: 0.1, alpha: 1))
            // Its corner is at the bottom left.
            context.fill(CGRect(x: 100, y: 20, width: 100, height: 120))
            return try #require(context.makeImage())
        }
        let edges = PictureEdges.of(try picture(.premultipliedLast))
        for (found, expected) in [(edges.minX, 0.25), (edges.width, 0.25), (edges.minY, 0.3), (edges.height, 0.6)] { #expect(abs(found - expected) < 0.01) }
        #expect(PictureEdges.of(try picture(.noneSkipLast)) == CGRect(x: 0, y: 0, width: 1, height: 1))
    }
}
