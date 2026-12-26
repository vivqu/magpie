import SwiftData
import SwiftUI

/// Where each photo goes on the wall: columns of equal width, with a few tiles two columns wide.
/// The same photos in the same order always give the same wall.
struct WallLayout: Equatable, Sendable {
    struct Photo: Equatable, Sendable {
        let file: String
        /// Width over height.
        let shape: Double
    }

    private(set) var frames: [CGRect] = []
    private(set) var height: CGFloat = 0

    static let empty = WallLayout(photos: [], width: 0)

    init(photos: [Photo], width: CGFloat) {
        let (margin, gap) = (Theme.Size.wallGap, Theme.Size.wallGap)
        let columns = max(2, Int((width - margin * 2 + gap) / (Theme.Size.minimumTile + gap)))
        let column = (width - margin * 2 - gap * CGFloat(columns - 1)) / CGFloat(columns)
        guard column > 0, !photos.isEmpty else { return }

        // Heights are counted in rows of one unit and one gap, so edges line up across the wall.
        var rows = Array(repeating: 0, count: columns)
        frames = Array(repeating: .zero, count: photos.count)
        func place(_ index: Int, at start: Int, span: Int) {
            let tileWidth = column * CGFloat(span) + gap * CGFloat(span - 1)
            let step = Theme.Size.wallRow + gap
            let count = max(2, Int(((tileWidth / photos[index].shape + gap) / step).rounded()))
            let top = rows[start..<start + span].max() ?? 0
            frames[index] = CGRect(x: margin + CGFloat(start) * (column + gap), y: margin + CGFloat(top) * step,
                                   width: tileWidth, height: CGFloat(count) * step - gap)
            for i in start..<start + span { rows[i] = top + count }
        }
        func placeNarrow(_ index: Int) { place(index, at: rows.firstIndex(of: rows.min()!)!, span: 1) }

        var waiting: [Int] = []
        for index in photos.indices {
            if columns > 2, Self.isWide(photos[index]) { waiting.append(index) } else { placeNarrow(index) }
            // A wide tile waits for two columns that end close together, so it leaves no hole above it.
            if let next = waiting.first {
                let spots = (0..<columns - 1).filter { abs(rows[$0] - rows[$0 + 1]) <= 1 }
                if let spot = spots.min(by: { rows[$0] + rows[$0 + 1] < rows[$1] + rows[$1 + 1] }),
                   max(rows[spot], rows[spot + 1]) <= rows.min()! + 3 {
                    place(next, at: spot, span: 2)
                    waiting.removeFirst()
                }
            }
        }
        waiting.forEach(placeNarrow)
        height = (frames.map(\.maxY).max() ?? 0) + margin
    }

    /// Picked by the photo's own file name, so it's the same every time. Tall photos would fill the whole window.
    private static func isWide(_ photo: Photo) -> Bool {
        guard photo.shape >= 0.95 else { return false }
        // Swift's own hash changes at every launch.
        let number = photo.file.utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
        return photo.shape > 1.3 || number % 4 == 0
    }
}

/// One photo on the wall, with the item it opens.
struct WallTile: Equatable, Identifiable, Sendable {
    let id: PersistentIdentifier
    let label: String
    let photo: WallLayout.Photo

    /// Every item with a photo, in the collection's order. Read away from the main thread.
    @concurrent static func all(in container: ModelContainer, files: ImageFiles = .shared) async -> [WallTile] {
        let context = ModelContext(container)
        var request = FetchDescriptor<ItemImage>(sortBy: [SortDescriptor(\.order)])
        request.relationshipKeyPathsForPrefetching = [\.item]
        var first: [PersistentIdentifier: (item: Item, file: String)] = [:]
        for image in (try? context.fetch(request)) ?? [] {
            if let item = image.item, first[item.persistentModelID] == nil { first[item.persistentModelID] = (item, image.originalFile) }
        }
        return first.values.sorted { $0.item.position < $1.item.position }.compactMap { item, file in
            guard let shape = files.shape(file) else { return nil }
            let label = item.brand.isEmpty ? item.name : "\(item.brand), \(item.name)"
            return WallTile(id: item.persistentModelID, label: label, photo: WallLayout.Photo(file: file, shape: shape))
        }
    }
}

/// A wall of photos from the collection. Items without a photo are only on All.
struct ExploreScreen: View {
    /// False while another screen is in front. The wall keeps its place, and VoiceOver skips it.
    var isShowing = true
    let open: (Item) -> Void
    /// Told how much of the first view has loaded, from 0 to 1.
    var progress: (Double) -> Void = { _ in }

    @Environment(\.modelContext) private var context
    @State private var tiles: [WallTile]?
    @State private var layout = WallLayout.empty
    @State private var visible = 0
    @State private var changes = 0

    /// Tiles are only drawn near what's on screen, checked each time the wall moves this far.
    private static let step: CGFloat = 400

    var body: some View {
        GeometryReader { proxy in
            if tiles?.isEmpty == true {
                PlaceholderScreen(text: "Nothing here yet")
            } else {
                ScrollView { wall(height: proxy.size.height).accessibilityHidden(!isShowing) }
                    .onScrollGeometryChange(for: Int.self) { Int(max(0, $0.visibleRect.minY) / Self.step) } action: { visible = $1 }
            }
            Color.clear
                .task(id: changes) { await load(size: proxy.size) }
                .onChange(of: proxy.size.width) { _, width in layout = WallLayout(photos: (tiles ?? []).map(\.photo), width: width) }
        }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in changes += 1 }
    }

    private func wall(height: CGFloat) -> some View {
        let shown = CGFloat(visible) * Self.step - Self.step ... CGFloat(visible) * Self.step + height + Self.step * 2
        let tiles = tiles ?? []
        return ZStack(alignment: .topLeading) {
            Color.clear.frame(height: layout.height)
            // The first check covers a layout made for an earlier set of tiles.
            if layout.frames.count == tiles.count {
                ForEach(tiles.indices.filter { layout.frames[$0].maxY > shown.lowerBound && layout.frames[$0].minY < shown.upperBound }.map { (tiles[$0], layout.frames[$0]) }, id: \.0.id) { tile, frame in
                    Button { show(tile) } label: {
                        StoredImage(file: tile.photo.file, fills: true)
                            .frame(width: frame.width, height: frame.height)
                            .background(Theme.Colors.tile)
                            .clipped()
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .photoMenu(tile.photo.file, name: tile.label)
                    .accessibilityLabel(tile.label)
                    .offset(x: frame.minX, y: frame.minY)
                }
            }
        }
    }

    private func load(size: CGSize) async {
        let found = await WallTile.all(in: context.container)
        guard !Task.isCancelled else { return }
        guard found != tiles else { return progress(1) }
        let new = WallLayout(photos: found.map(\.photo), width: size.width)
        if tiles == nil {
            progress(0.3)
            // The first view's photos are read before it shows, so it never appears half empty.
            let first = zip(found, new.frames).filter { $1.minY < size.height }.map { $0.0.photo.file }
            await withTaskGroup { group in
                for file in first { group.addTask { _ = await ImageCache.shared.load(file, .small) } }
                var done = 0.0
                for await _ in group {
                    done += 1
                    progress(0.3 + 0.7 * done / Double(first.count))
                }
            }
        }
        (tiles, layout) = (found, new)
        let photos = found.map(\.photo)
        Task.detached { LoadingPhotos.save(LoadingPhotos.pick(from: photos)) }
        progress(1)
    }

    /// Looked up again, in case the item has just been deleted.
    private func show(_ tile: WallTile) {
        let id = tile.id
        if let item = try? context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.persistentModelID == id })).first { open(item) }
    }
}
