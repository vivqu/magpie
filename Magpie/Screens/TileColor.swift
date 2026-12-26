import CoreGraphics
import simd

/// The light colors behind cutouts on Explore.
nonisolated enum TileColor: String, CaseIterable, Sendable {
    case yellow, green, pink, purple, blue

    var hex: UInt32 {
        switch self {
        case .yellow: 0xFBEDBE
        case .green: 0xCFEFE3
        case .pink: 0xFBDBDF
        case .purple: 0xE2E0F9
        case .blue: 0xD1EAFC
        }
    }

    /// Where it sits on the color wheel, in degrees.
    private var hue: Double { Self.hue(SIMD3(Double(hex >> 16 & 0xFF), Double(hex >> 8 & 0xFF), Double(hex & 0xFF)) / 255)! }

    /// Nil for a gray.
    private static func hue(_ color: SIMD3<Double>) -> Double? {
        let (most, least) = (color.max(), color.min())
        guard most > least else { return nil }
        let part = if color.x == most { (color.y - color.z) / (most - least) }
            else if color.y == most { 2 + (color.z - color.x) / (most - least) }
            else { 4 + (color.x - color.y) / (most - least) }
        return (part * 60 + 360).truncatingRemainder(dividingBy: 360)
    }

    /// The color closest to a cutout's own main color. Nil when it's mostly black, white or gray.
    static func nearest(to image: CGImage) -> TileColor? {
        let side = 48
        var data = [UInt8](repeating: 0, count: side * side * 4)
        let isDrawn = data.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard isDrawn else { return nil }
        var (solid, colorful) = (0, 0)
        var weights: [TileColor: Double] = [:]
        let hues = allCases.map { ($0, $0.hue) }
        for start in stride(from: 0, to: data.count, by: 4) where data[start + 3] > 200 {
            solid += 1
            let color = SIMD3(Double(data[start]), Double(data[start + 1]), Double(data[start + 2])) / 255
            let strength = color.max() - color.min()
            guard strength > 0.1, let hue = hue(color) else { continue }
            colorful += 1
            func apart(_ other: Double) -> Double { min(abs(hue - other), 360 - abs(hue - other)) }
            weights[hues.min { apart($0.1) < apart($1.1) }!.0, default: 0] += strength
        }
        guard Double(colorful) > Double(solid) * 0.3 else { return nil }
        // Compared in a fixed order, so a tie always goes the same way.
        return allCases.max { weights[$0, default: 0] < weights[$1, default: 0] }
    }
}

/// Gives each cutout's tile a color. Two tiles side by side, or one above the other, never share one.
nonisolated enum TileColors {
    struct Tile {
        let file: String
        let frame: CGRect
        /// The color to keep away from when there's a choice.
        let near: TileColor?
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
        var chosen = [TileColor?](repeating: nil, count: tiles.count)
        var uses = Dictionary(uniqueKeysWithValues: all.map { ($0, 0) })
        func cost(_ color: TileColor, _ index: Int) -> Double {
            let least = uses.values.min()!
            // Swift's own hash changes at every launch.
            let chance = "\(tiles[index].file) \(color.rawValue)".utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
            return Double(uses[color]! - least) + (tiles[index].near == color ? 5 : 0)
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
