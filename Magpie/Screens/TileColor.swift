import CoreGraphics
import Foundation
import simd

/// The five shades behind cutouts on Explore. To change them, change the values here.
nonisolated enum TileColor: String, CaseIterable, Sendable {
    case one, two, three, four, five

    var hex: UInt32 {
        switch self {
        case .one: 0xF8F5EE
        case .two: 0xF5F0E6
        case .three: 0xF8F3E3
        case .four: 0xEEEAE1
        case .five: 0xF3F3F5
        }
    }

    /// Shades that never touch: the same one twice, and the two that look nearly alike.
    func clashes(with other: TileColor) -> Bool { self == other || Set([self, other]) == [.one, .two] }

    /// The three warm ones are close, so a darker one or the gray goes between them where there's room.
    var isWarm: Bool { self == .one || self == .two || self == .three }

    /// Color looks stronger over a big area, so the large squares do without the warmest.
    static let forLarge: [TileColor] = [.two, .four, .five]

    /// How much each shade should be avoided behind a product, from 0 to 1. White goes on the warmest or the darkest shade first, then on gray.
    /// Yellow keeps away from the warmest. For the rest, only shades a product could be lost against count.
    static func closeness(to product: ProductColor) -> [TileColor: Double] {
        let lab = product.lab
        let (strength, hue) = (simd_length(SIMD2(lab.y, lab.z)), atan2(lab.z, lab.y) * 180 / .pi)
        if lab.x > 78, strength < 8 { return [.one: 1, .two: 1, .five: 0.4] }
        if lab.x > 55, strength > 18, (70...115).contains(hue) { return [.three: 1] }
        let apart = allCases.map { ($0, simd_distance(ProductColor(hex: $0.hex).lab, lab)) }
        let (least, most) = (apart.map(\.1).min()!, apart.map(\.1).max()!)
        let risk = min(max((50 - least) / 25, 0), 1)
        return Dictionary(uniqueKeysWithValues: apart.map { ($0, risk * (most - $1) / max(most - least, 0.001)) })
    }
}

/// A cutout's own color, the middle of all of it. It's kept with the photo, so the shades can change without looking again.
nonisolated struct ProductColor: Equatable, Sendable {
    let hex: UInt32
    var text: String { "#" + String(format: "%06X", hex) }

    init(hex: UInt32) { self.hex = hex }

    init?(_ text: String) {
        guard text.count == 7, text.hasPrefix("#"), let hex = UInt32(text.dropFirst(), radix: 16) else { return nil }
        self.hex = hex
    }

    /// White for a picture with nothing solid in it.
    init(of image: CGImage) {
        let side = 48
        var data = [UInt8](repeating: 0, count: side * side * 4)
        data.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        var (sum, count) = (SIMD3<Double>.zero, 0.0)
        for start in stride(from: 0, to: data.count, by: 4) where data[start + 3] > 200 {
            sum += SIMD3(Double(data[start]), Double(data[start + 1]), Double(data[start + 2])) * 255 / Double(data[start + 3])
            count += 1
        }
        let color = count == 0 ? SIMD3(repeating: 255) : simd_min(sum / count, SIMD3(repeating: 255))
        hex = UInt32(color.x.rounded()) << 16 | UInt32(color.y.rounded()) << 8 | UInt32(color.z.rounded())
    }

    /// CIE Lab, where distance is about how different two colors look.
    var lab: SIMD3<Double> {
        func linear(_ shift: UInt32) -> Double {
            let value = Double(hex >> shift & 0xFF) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        func curve(_ value: Double) -> Double { value > 0.008856 ? cbrt(value) : 7.787 * value + 16.0 / 116 }
        let (r, g, b) = (linear(16), linear(8), linear(0))
        let x = curve((0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.9505)
        let y = curve(0.2126 * r + 0.7152 * g + 0.0722 * b)
        let z = curve((0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.089)
        return SIMD3(116 * y - 16, 500 * (x - y), 200 * (y - z))
    }
}

/// Gives each cutout's tile a color. Two tiles side by side, or one above the other, never share one.
nonisolated enum TileColors {
    struct Tile {
        let file: String
        let frame: CGRect
        let product: ProductColor?
        /// True for a square two columns wide.
        var isLarge = false
    }

    /// The same tiles always get the same colors.
    static func pick(for tiles: [Tile], gap: CGFloat) -> [TileColor] {
        let order = tiles.indices.sorted { (tiles[$0].frame.minY, tiles[$0].frame.minX) < (tiles[$1].frame.minY, tiles[$1].frame.minX) }
        var beside = Array(repeating: [Int](), count: tiles.count)
        var corners = beside
        var open: [Int] = []
        for index in order {
            let frame = tiles[index].frame
            open.removeAll { tiles[$0].frame.maxY + gap * 1.5 < frame.minY }
            for other in open {
                let next = tiles[other].frame
                // How far they overlap on each side, where a gap between them counts as less than nothing.
                let across = min(frame.maxX, next.maxX) - max(frame.minX, next.minX)
                let down = min(frame.maxY, next.maxY) - max(frame.minY, next.minY)
                guard across > -gap * 1.5, down > -gap * 1.5 else { continue }
                if across > 1 || down > 1 {
                    beside[index].append(other)
                    beside[other].append(index)
                } else {
                    corners[index].append(other)
                    corners[other].append(index)
                }
            }
            open.append(index)
        }

        let all = TileColor.allCases
        let closeness = tiles.map { $0.product.map(TileColor.closeness) ?? [:] }
        let allowed = tiles.map { $0.isLarge ? TileColor.forLarge : all }
        var chosen = [TileColor?](repeating: nil, count: tiles.count)
        var uses = Dictionary(uniqueKeysWithValues: all.map { ($0, 0) })
        func cost(_ color: TileColor, _ index: Int) -> Double {
            let least = uses.values.min()!
            // Swift's own hash changes at every launch.
            let chance = "\(tiles[index].file) \(color.rawValue)".utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
            let warm = color.isWarm ? Double(beside[index].count { chosen[$0]?.isWarm ?? false }) : 0
            return Double(uses[color]! - least) + warm + closeness[index][color, default: 0] * 5
                + Double(corners[index].count { chosen[$0] == color }) * (color == .five ? 4 : 1.5) + Double(chance >> 8 & 0xFFFF) / 0xFFFF * 1.5
        }
        func free(_ index: Int) -> [TileColor] { allowed[index].filter { color in !beside[index].contains { chosen[$0]?.clashes(with: color) ?? false } } }
        func set(_ index: Int, _ color: TileColor) {
            if let old = chosen[index] { uses[old]! -= 1 }
            chosen[index] = color
            uses[color]! += 1
        }
        // The large ones have the fewest shades to choose from, so they go first.
        for index in order.filter({ tiles[$0].isLarge }) + order.filter({ !tiles[$0].isLarge }) {
            if free(index).isEmpty { makeRoom(at: index) }
            let options = free(index)
            // If there's truly no room, two shades that look alike may touch, but never two the same.
            let different = allowed[index].filter { color in !beside[index].contains { chosen[$0] == color } }
            set(index, (options.isEmpty ? different.isEmpty ? allowed[index] : different : options).min { cost($0, index) < cost($1, index) }!)
        }

        improve()

        /// Every shade is around this tile already, so two of them are swapped along a chain of neighbors.
        /// The two that look alike move as one.
        func makeRoom(at index: Int) {
            for from in all where from != .two {
                for to in all where to != from && to != .two {
                    func isLike(_ tile: Int, _ color: TileColor) -> Bool { chosen[tile]?.clashes(with: color) ?? false }
                    var chain = Set(beside[index].filter { isLike($0, from) })
                    var next = Array(chain)
                    while let tile = next.popLast() {
                        let wanted = isLike(tile, from) ? to : from
                        for other in beside[tile] where isLike(other, wanted) && chain.insert(other).inserted { next.append(other) }
                    }
                    // It frees a color only when the chain doesn't come back to this tile.
                    guard !beside[index].contains(where: { chain.contains($0) && isLike($0, to) }) else { continue }
                    guard chain.allSatisfy({ tile in allowed[tile].contains { $0.clashes(with: isLike(tile, from) ? to : from) } }) else { continue }
                    for tile in chain.sorted() {
                        let new = isLike(tile, from) ? to : from
                        set(tile, new == .one && (uses[.two]! < uses[.one]! || !allowed[tile].contains(.one)) ? .two : new)
                    }
                    return
                }
            }
        }
        /// Goes over the wall a few times. A tile changes shade, or trades along a chain of neighbors, when that suits the products better,
        /// spreads the gray or evens out how often each shade is used.
        func improve() {
            /// How well a tile's shade suits it. Lower is better.
            func cost(at tile: Int) -> Double {
                let color = chosen[tile]!
                let touching = beside[tile].reduce(0.0) { $0 + (chosen[$1] == color ? 200 : chosen[$1]!.clashes(with: color) ? 40 : 0) }
                return touching + closeness[tile][color, default: 0] * 5 + (color.isWarm ? Double(beside[tile].count { chosen[$0]!.isWarm }) * 0.8 : 0) + Double(corners[tile].count { chosen[$0] == color }) * (color == .five ? 1 : 0.4)
            }
            func evenness() -> Double { uses.values.reduce(0) { $0 + Double($1 * $1) } * 0.3 }
            /// Makes the changes, and takes them back unless they help.
            func attempt(_ changes: [(tile: Int, color: TileColor)]) -> Bool {
                let tiles = changes.map(\.tile)
                let old = tiles.map { chosen[$0]! }
                let before = tiles.reduce(evenness()) { $0 + cost(at: $1) }
                for change in changes { set(change.tile, change.color) }
                if tiles.reduce(evenness(), { $0 + cost(at: $1) }) < before - 0.01 { return true }
                for (tile, color) in zip(tiles, old) { set(tile, color) }
                return false
            }
            for _ in 0..<4 {
                var isBetter = false
                for index in order {
                    for color in allowed[index] where color != chosen[index] && attempt([(index, color)]) { isBetter = true }
                    for to in all where to != .two && !chosen[index]!.clashes(with: to) {
                        let from = chosen[index]!
                        var chain: Set = [index]
                        var next = [index]
                        while let tile = next.popLast() {
                            let wanted = chosen[tile]!.clashes(with: from) ? to : from
                            for other in beside[tile] where chosen[other]!.clashes(with: wanted) && chain.insert(other).inserted { next.append(other) }
                        }
                        let changes = chain.sorted().map { tile in
                            let new = chosen[tile]!.clashes(with: from) ? to : from
                            // Of the two that look alike, the one that's used less.
                            return (tile, new == .one || new == .two ? (uses[.one]! <= uses[.two]! && allowed[tile].contains(.one) ? TileColor.one : .two) : new)
                        }
                        if changes.allSatisfy({ allowed[$0.0].contains($0.1) }), attempt(changes) { isBetter = true }
                    }
                }
                if !isBetter { break }
            }
        }
        return chosen.map { $0! }
    }
}
