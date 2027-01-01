import SwiftUI

/// Puts boxes of pictures in rows that fill the width, for Collection by type and by color.
nonisolated enum BoxPacking {
    struct Box: Equatable {
        let index: Int
        let width: CGFloat
        /// The pictures on each of its lines, as places in the box's own list.
        let lines: [Range<Int>]
    }

    struct Row: Equatable {
        let boxes: [Box]
        /// The height of every picture in the row.
        let picture: CGFloat
        let height: CGFloat
    }

    /// Between two pictures, and between a picture and the edge of its box.
    static let gap: CGFloat = 16
    static let edge: CGFloat = 24
    /// What pictures are as high as where there's a choice, and the least and the most they can be.
    static let usual: CGFloat = 160
    static let least: CGFloat = 120
    static let most: CGFloat = 200

    /// A picture's width over its height, kept within what looks right beside others. A very wide one is less high than the rest.
    static func shape(_ shape: Double?) -> CGFloat { min(max(CGFloat(shape ?? 1), 0.4), 1.8) }

    /// `boxes` has the shape of every picture in each box. They stay in order.
    static func rows(_ boxes: [[CGFloat]], width: CGFloat) -> [Row] {
        guard width > 2 * edge else { return [] }
        var rows: [Row] = []
        var current: [Int] = []
        /// How high the pictures are when these boxes, each on one line, fill the width.
        func picture(_ indices: [Int]) -> CGFloat {
            let spaces = indices.reduce(0) { $0 + blank(boxes[$1].count) }
            return (width - spaces) / max(indices.reduce(0) { $0 + boxes[$1].reduce(0, +) }, 0.01)
        }
        func finish() {
            guard !current.isEmpty else { return }
            rows.append(oneLine(current, boxes, width: width, picture: min(picture(current), most)))
            current = []
        }
        for index in boxes.indices where !boxes[index].isEmpty {
            if picture([index]) < least {
                finish()
                rows.append(manyLines(index, boxes[index], width: width))
            } else if current.isEmpty || picture(current + [index]) >= least {
                // One more may make the pictures too small. Whichever is closer to the usual height wins.
                if !current.isEmpty, picture(current) < most, abs(picture(current) - usual) < abs(picture(current + [index]) - usual) { finish() }
                current.append(index)
            } else {
                finish()
                current = [index]
            }
        }
        finish()
        return rows
    }

    private static func blank(_ count: Int) -> CGFloat { 2 * edge + gap * CGFloat(max(count - 1, 0)) }

    /// Space that's left over is shared out, and the pictures stay at the left of their boxes.
    private static func oneLine(_ indices: [Int], _ boxes: [[CGFloat]], width: CGFloat, picture: CGFloat) -> Row {
        let natural = indices.map { blank(boxes[$0].count) + boxes[$0].reduce(0, +) * picture }
        let scale = width / natural.reduce(0, +)
        return Row(boxes: zip(indices, natural).map { Box(index: $0, width: $1 * scale, lines: [0..<boxes[$0].count]) },
                   picture: picture, height: picture + 2 * edge)
    }

    /// A box with more than fits on a line, in as few lines as it can, each about as long.
    private static func manyLines(_ index: Int, _ shapes: [CGFloat], width: CGFloat) -> Row {
        func fits(_ longest: CGFloat, _ picture: CGFloat) -> [Range<Int>] {
            var (lines, start, used): ([Range<Int>], Int, CGFloat) = ([], 0, 0)
            for (place, shape) in shapes.enumerated() {
                let next = used + shape * picture + (place == start ? 0 : gap)
                if place > start, next > longest {
                    lines.append(start..<place)
                    (start, used) = (place, shape * picture)
                } else {
                    used = next
                }
            }
            return lines + [start..<shapes.count]
        }
        let room = width - 2 * edge
        let count = fits(room, usual).count
        // The shortest length that still takes no more lines.
        var (low, high) = (CGFloat(0), room)
        for _ in 0..<20 {
            let middle = (low + high) / 2
            if fits(middle, usual).count <= count { high = middle } else { low = middle }
        }
        let lines = fits(high, usual)
        let picture = lines.map { line in (room - gap * CGFloat(line.count - 1)) / shapes[line].reduce(0, +) }.min() ?? usual
        let height = min(picture, most)
        return Row(boxes: [Box(index: index, width: width, lines: lines)], picture: height,
                   height: height * CGFloat(lines.count) + gap * CGFloat(lines.count - 1) + 2 * edge)
    }

    /// A shade for every box, in the same order as `rows`. Two boxes that touch never share one.
    static func shades(_ rows: [Row], names: [String], colors: [ProductColor?]) -> [Int: TileColor] {
        var tiles: [(index: Int, tile: TileColors.Tile)] = []
        var y: CGFloat = 0
        for row in rows {
            var x: CGFloat = 0
            for box in row.boxes {
                tiles.append((box.index, TileColors.Tile(file: names[box.index], frame: CGRect(x: x, y: y, width: box.width, height: row.height), product: colors[box.index])))
                x += box.width
            }
            y += row.height
        }
        return Dictionary(uniqueKeysWithValues: zip(tiles.map(\.index), TileColors.pick(for: tiles.map(\.tile), gap: 1)))
    }
}

/// Some of the things on Collection that belong together.
struct ItemGroup: Identifiable {
    /// What VoiceOver calls it. Nothing on screen says so.
    let name: String
    let items: [Item]
    var id: String { name }

    /// More than this many things of one category are split up by type.
    static let most = 8

    /// A box for each category, or for each of its types when it's a big one or `splits` says so.
    static func byType(_ items: [Item], splits: Bool) -> [ItemGroup] {
        sorted(items, by: \.category).flatMap { category, items in
            let name = category.isEmpty ? "No category" : category
            guard splits || items.count > most else { return [ItemGroup(name: name, items: items)] }
            let types = sorted(items, by: \.type)
            return types.map { type, items in
                ItemGroup(name: types.count == 1 && type.isEmpty ? name : "\(name), \(type.isEmpty ? "other" : type)", items: items)
            }
        }
    }

    /// A box for each color, then one for everything without a cutout.
    static func byColor(_ items: [Item]) -> [ItemGroup] {
        let groups = Dictionary(grouping: items, by: \.colorGroup)
        return (ColorGroup.allCases.map(Optional.some) + [nil]).compactMap { color in
            groups[color].map { ItemGroup(name: color?.label ?? "Other", items: $0) }
        }
    }

    /// By name, with what has none at the end.
    private static func sorted(_ items: [Item], by key: (Item) -> String) -> [(String, [Item])] {
        Dictionary(grouping: items, by: key).sorted { a, b in
            a.key.isEmpty != b.key.isEmpty ? b.key.isEmpty : a.key.localizedStandardCompare(b.key) == .orderedAscending
        }.map { ($0.key, $0.value) }
    }
}

/// Ruled boxes of pictures, without labels.
struct ItemBoxes: View {
    let groups: [ItemGroup]
    /// Whether the boxes are on the tile colors. Otherwise they're on paper.
    let isShaded: Bool
    let isShowing: Bool
    let open: (Item) -> Void

    /// The edges of every picture, which the sizes come from. Nothing shows until they're known, for a moment after opening.
    @State private var edges: [String: CGRect]?

    var body: some View {
        let files = groups.flatMap { $0.items.compactMap { $0.orderedImages.first?.shownFile } }
        let known = edges ?? PictureEdges.known(files)
        GeometryReader { proxy in
            if edges != nil || known.count == Set(files).count { list(width: proxy.size.width, edges: known) }
        }
        // Again when a missing photo arrives.
        .task(id: files + ["\(ImageCache.arrivals.count)"]) {
            await PictureEdges.find(files)
            if !Task.isCancelled { edges = PictureEdges.known(files) }
        }
    }

    private func list(width: CGFloat, edges: [String: CGRect]) -> some View {
        let rows = BoxPacking.rows(groups.map { $0.items.map { BoxPacking.shape(shape($0, edges)) } }, width: width)
        let shades = isShaded ? BoxPacking.shades(rows, names: groups.map(\.name), colors: groups.map { $0.items.first?.orderedImages.first?.nearColor.flatMap { ProductColor($0) } }) : [:]
        return ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 0) {
                        ForEach(row.boxes, id: \.index) { box in
                            self.box(groups[box.index], box, in: row, edges: edges)
                                .background(shades[box.index].map(Theme.Colors.shade) ?? Theme.Colors.paper)
                                .overlay(alignment: .trailing) {
                                    // No line against the window's edge.
                                    if box != row.boxes.last { Theme.Colors.ink.frame(width: Theme.Size.line) }
                                }
                        }
                    }
                    .overlay(alignment: .bottom) { Theme.Colors.ink.frame(height: Theme.Size.line) }
                }
            }
            .accessibilityHidden(!isShowing)
        }
    }

    /// Width over height of what's in the picture. Nil without one.
    private func shape(_ item: Item, _ edges: [String: CGRect]) -> Double? {
        guard let image = item.orderedImages.first, let shape = image.shape else { return nil }
        return edges[image.shownFile].map { shape * $0.width / $0.height } ?? shape
    }

    private func box(_ group: ItemGroup, _ box: BoxPacking.Box, in row: BoxPacking.Row, edges: [String: CGRect]) -> some View {
        VStack(alignment: .leading, spacing: BoxPacking.gap) {
            ForEach(box.lines, id: \.lowerBound) { line in
                HStack(spacing: BoxPacking.gap) {
                    ForEach(group.items[line], id: \.persistentModelID) { item in picture(item, height: row.picture, edges: edges) }
                }
            }
        }
        .padding(BoxPacking.edge)
        .frame(width: box.width, height: row.height, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(group.name)
    }

    private func picture(_ item: Item, height: CGFloat, edges: [String: CGRect]) -> some View {
        let image = item.orderedImages.first
        let shape = shape(item, edges)
        let width = BoxPacking.shape(shape) * height
        return Button { open(item) } label: {
            Group {
                if let image, let shape, let edges = edges[image.shownFile], let whole = image.shape {
                    // As big as fits, with the clear space around it left outside.
                    let tall = min(height, width / shape) / edges.height
                    StoredImage(file: image.shownFile)
                        .frame(width: tall * whole, height: tall)
                        .offset(x: (0.5 - edges.midX) * tall * whole, y: (0.5 - edges.midY) * tall)
                } else if let image {
                    StoredImage(file: image.shownFile)
                } else {
                    MissingImage()
                }
            }
            .frame(width: width, height: height)
            .contentShape(.rect)
        }
        .quiet()
        .photoMenu(image?.shownFile, name: item.name)
        .help(item.name)
        .accessibilityLabel(item.name)
    }
}
