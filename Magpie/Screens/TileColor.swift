import CoreGraphics
import Foundation
import simd

/// The five shades behind cutouts on Explore. To change them, change the values here.
nonisolated enum TileColor: String, CaseIterable, Sendable {
    case one, two, three, four, five

    var hex: UInt32 {
        switch self {
        case .one: 0xF6F0E2
        case .two: 0xF3E9CF
        case .three: 0xEFDFB5
        case .four: 0xF6E5AE
        case .five: 0xE9DFCB
        }
    }

    /// How much each shade should be avoided behind a product, from 0 to 1. Only shades it could be lost against count,
    /// so a pale product goes on a deeper shade, and a dark or strong one can go on any.
    static func closeness(to product: ProductColor) -> [TileColor: Double] {
        let apart = allCases.map { ($0, simd_distance(ProductColor(hex: $0.hex).lab, product.lab)) }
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
        var chosen = [TileColor?](repeating: nil, count: tiles.count)
        var uses = Dictionary(uniqueKeysWithValues: all.map { ($0, 0) })
        func cost(_ color: TileColor, _ index: Int) -> Double {
            let least = uses.values.min()!
            // Swift's own hash changes at every launch.
            let chance = "\(tiles[index].file) \(color.rawValue)".utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
            return Double(uses[color]! - least) + closeness[index][color, default: 0] * 5
                + Double(corners[index].count { chosen[$0] == color }) * 1.5 + Double(chance >> 8 & 0xFFFF) / 0xFFFF * 1.5
        }
        func free(_ index: Int) -> [TileColor] { all.filter { color in !beside[index].contains { chosen[$0] == color } } }
        func set(_ index: Int, _ color: TileColor) {
            if let old = chosen[index] { uses[old]! -= 1 }
            chosen[index] = color
            uses[color]! += 1
        }
        for index in order {
            if free(index).isEmpty { makeRoom(at: index) }
            let options = free(index)
            set(index, (options.isEmpty ? all : options).min { cost($0, index) < cost($1, index) }!)
        }

        /// Five different colors are around this tile already, so two of them are swapped along a chain of neighbors.
        func makeRoom(at index: Int) {
            for from in all {
                for to in all where to != from {
                    var chain = Set(beside[index].filter { chosen[$0] == from })
                    var next = Array(chain)
                    while let tile = next.popLast() {
                        let wanted = chosen[tile] == from ? to : from
                        for other in beside[tile] where chosen[other] == wanted && chain.insert(other).inserted { next.append(other) }
                    }
                    // It frees a color only when the chain doesn't come back to this tile.
                    guard !beside[index].contains(where: { chain.contains($0) && chosen[$0] == to }) else { continue }
                    for tile in chain.sorted() { set(tile, chosen[tile] == from ? to : from) }
                    return
                }
            }
        }
        return chosen.map { $0! }
    }
}
