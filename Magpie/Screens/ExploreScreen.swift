import SwiftData
import SwiftUI

/// Where each photo goes on the wall: squares and portraits one column wide, and a few squares two columns wide.
/// Nothing is wider than it is tall. The same photos in the same order always give the same wall.
struct WallLayout: Equatable, Sendable {
    struct Photo: Equatable, Sendable {
        let file: String
        /// Width over height.
        let shape: Double
        /// True for a cutout, whose tile gets a color.
        var isCutout = false
        var product: ProductColor?
    }

    private(set) var frames: [CGRect] = []
    /// Nil for a photo with a background of its own.
    private(set) var colors: [TileColor?] = []
    private(set) var height: CGFloat = 0

    static let empty = WallLayout(photos: [], width: 0)

    init(photos: [Photo], width: CGFloat) {
        let (margin, gap) = (Theme.Size.wallGap, Theme.Size.wallGap)
        let columns = max(2, Int((width - margin * 2 + gap) / (Theme.Size.minimumTile + gap)))
        let column = (width - margin * 2 - gap * CGFloat(columns - 1)) / CGFloat(columns)
        guard column > 0, !photos.isEmpty else { return }

        // Heights are counted in half squares, gaps included, so every mix of tiles lines up again.
        let step = (column + gap) / 2
        var rows = Array(repeating: 0, count: columns)
        frames = Array(repeating: .zero, count: photos.count)
        func place(_ index: Int, at start: Int, _ tile: Tile) {
            let top = rows[start]
            frames[index] = CGRect(x: margin + CGFloat(start) * (column + gap), y: margin + CGFloat(top) * step,
                                   width: column * CGFloat(tile.columns) + gap * CGFloat(tile.columns - 1), height: CGFloat(tile.rows) * step - gap)
            for i in start..<start + tile.columns { rows[i] = top + tile.rows }
        }
        let large = columns > 2 ? Self.large(photos) : []
        var waiting: [Int] = []
        func placeNarrow(_ index: Int) {
            let tile = photos[index].shape < Self.tallest ? Tile.portrait : .square
            let least = rows.min()!
            // While a large square waits, a place that levels two columns for it comes first.
            let leveling = waiting.isEmpty ? nil : rows.indices.first { column in
                let bottom = rows[column] + tile.rows
                return rows[column] <= least + 1 && ((column > 0 && rows[column - 1] == bottom) || (column + 1 < columns && rows[column + 1] == bottom))
            }
            place(index, at: leveling ?? rows.firstIndex(of: least)!, tile)
        }

        for index in photos.indices {
            if large.contains(index) { waiting.append(index) } else { placeNarrow(index) }
            // A large square waits for two columns that end level, so it never leaves a hole.
            if let next = waiting.first, let spot = (0..<columns - 1).filter({ rows[$0] == rows[$0 + 1] }).min(by: { rows[$0] < rows[$1] }),
               rows[spot] <= rows.min()! + 3 {
                place(next, at: spot, .large)
                waiting.removeFirst()
            }
        }
        waiting.forEach(placeNarrow)
        let cutouts = photos.indices.filter { photos[$0].isCutout }
        let picked = TileColors.pick(for: cutouts.map { TileColors.Tile(file: photos[$0].file, frame: frames[$0], product: photos[$0].product, isLarge: frames[$0].width > column * 1.5) }, gap: gap)
        colors = Array(repeating: nil, count: photos.count)
        for (index, color) in zip(cutouts, picked) { colors[index] = color }
        height = (frames.map(\.maxY).max() ?? 0) + margin
    }

    private enum Tile {
        case square, portrait, large
        var columns: Int { self == .large ? 2 : 1 }
        var rows: Int {
            switch self {
            case .square: 2
            case .portrait: 3
            case .large: 4
            }
        }
    }

    /// Width over height of the tile a photo gets. A portrait's changes by a hair with the window's width.
    static func tileShape(for shape: Double) -> Double { shape < tallest ? 0.65 : 1 }

    /// Photos narrower than this get a portrait tile.
    private static let tallest = 0.85

    /// One of every six photos that suit a square. Which one comes from a file name, so it's the same every time.
    private static func large(_ photos: [Photo]) -> Set<Int> {
        let square = photos.indices.filter { photos[$0].shape >= tallest }
        return Set(stride(from: 0, to: square.count - 5, by: 6).map { start in
            // Swift's own hash changes at every launch.
            let number = photos[square[start]].file.utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
            return square[start + Int(number % 6)]
        })
    }
}

/// One photo on the wall, with the item it opens.
struct WallTile: Equatable, Identifiable, Sendable {
    let id: PersistentIdentifier
    let label: String
    let photo: WallLayout.Photo
    let fit: PhotoFit?
    /// The item's place in the collection.
    let position: Int

    /// Every saved item with a photo, in the collection's order. Owned ones are only on Collection. Read away from the main thread.
    @concurrent static func all(in container: ModelContainer, files: ImageFiles = .shared) async -> [WallTile] {
        let context = ModelContext(container)
        var request = FetchDescriptor<ItemImage>(predicate: #Predicate { !$0.isUnused }, sortBy: [SortDescriptor(\.order)])
        request.relationshipKeyPathsForPrefetching = [\.item]
        var first: [PersistentIdentifier: (item: Item, image: ItemImage)] = [:]
        for image in (try? context.fetch(request)) ?? [] {
            if let item = image.item, !item.isOwned, first[item.persistentModelID] == nil { first[item.persistentModelID] = (item, image) }
        }
        return first.values.sorted { $0.item.position < $1.item.position }.compactMap { item, image in
            let file = image.shownFile
            guard let shape = image.shape ?? files.shape(file) else { return nil }
            let fit = image.tileFit.flatMap(PhotoFit.init)
            let label = item.brand.isEmpty ? item.name : "\(item.brand), \(item.name)"
            return WallTile(id: item.persistentModelID, label: label, photo: WallLayout.Photo(file: file, shape: shape, isCutout: fit == .spaced, product: image.nearColor.flatMap { ProductColor($0) }), fit: fit, position: item.position)
        }
    }
}

/// A wall of photos of saved items. Those without a photo are only on Saved.
struct ExploreScreen: View {
    /// False while another screen is in front. The wall keeps its place, and VoiceOver skips it.
    var isShowing = true
    /// Goes up each time the wall should go back to the top. Its order stays.
    var clicks = 0
    let open: (Item) -> Void
    /// Opens the add page.
    var add: () -> Void = {}
    /// Told how much of the first view has loaded, from 0 to 1.
    var progress: (Double) -> Void = { _ in }

    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// In the wall's order.
    @State private var tiles: [WallTile]?
    /// True when there are no saved items at all, with or without photos.
    @State private var isNothingSaved = false
    @State private var seed = ExploreOrder.seed()
    @State private var pulling = PullState()
    @State private var isShuffling = false
    @State private var place = ScrollPosition()
    @State private var layout = WallLayout.empty
    @State private var visible = 0
    @State private var changes = 0

    /// Tiles are only drawn near what's on screen, checked each time the wall moves this far.
    private static let step: CGFloat = 400

    var body: some View {
        GeometryReader { proxy in
            if isNothingSaved {
                EmptyExplore(isShowing: isShowing, add: add)
            } else if tiles?.isEmpty == true {
                PlaceholderScreen(text: "Nothing here yet")
            } else {
                ScrollView {
                    // Two walls for a moment, while a new order fades in over the old one.
                    ZStack(alignment: .top) { wall(height: proxy.size.height).id(seed).transition(.opacity) }
                        .background(alignment: .top) { WallGlide(clicks: clicks, reduceMotion: reduceMotion).frame(height: 1) }
                        .accessibilityHidden(!isShowing)
                }
                    .modifier(Pulled(state: pulling))
                    .scrollPosition($place)
                    .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top < 1 } action: { pulling.isAtTop = $1 }
                    .background(PullListener(isOn: isShowing && tiles != nil) { step in
                        pulling.take(step, reduceMotion: reduceMotion) { shuffle(size: proxy.size) }
                    })
                    .overlay(alignment: .top) { PullEye(state: pulling) }
                    .focusedSceneValue(\.shuffleExplore, isShowing && tiles != nil ? {
                        place.scrollTo(edge: .top)
                        shuffle(size: proxy.size)
                    } : nil)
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
                ForEach(tiles.indices.filter { layout.frames[$0].maxY > shown.lowerBound && layout.frames[$0].minY < shown.upperBound }.map { (tiles[$0], layout.frames[$0], layout.colors[$0]) }, id: \.0.id) { tile, frame, color in
                    Button { show(tile) } label: {
                        TilePhoto(file: tile.photo.file, size: frame.size, fit: tile.fit, color: color.map(Theme.Colors.shade) ?? Theme.Colors.tile)
                            .contentShape(.rect)
                    }
                    .quiet()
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
        isNothingSaved = (try? context.fetchCount(FetchDescriptor<Item>(predicate: #Predicate { !$0.isOwned }))) == 0
        let sorted = ExploreOrder.sorted(found, seed: seed, position: \.position)
        guard sorted != tiles else { return progress(1) }
        let new = WallLayout(photos: sorted.map(\.photo), width: size.width)
        if tiles == nil {
            progress(0.3)
            // The first view's photos are read before it shows, so it never appears half empty.
            await readFirst(sorted, new, height: size.height) { progress(0.3 + 0.7 * $0) }
        }
        (tiles, layout) = (sorted, new)
        Task.detached { LoadingPhotos.save(LoadingPhotos.pick(from: found)) }
        progress(1)
    }

    /// Reads the photos at the top of the wall.
    private func readFirst(_ tiles: [WallTile], _ layout: WallLayout, height: CGFloat, progress: (Double) -> Void = { _ in }) async {
        let first = zip(tiles, layout.frames).filter { $1.minY < height }.map { $0.0.photo.file }
        await withTaskGroup { group in
            for file in first { group.addTask { _ = await ImageCache.shared.load(file, .small) } }
            var done = 0.0
            for await _ in group {
                done += 1
                progress(done / Double(first.count))
            }
        }
    }

    /// The only thing that changes the order.
    private func shuffle(size: CGSize) {
        guard !isShuffling, let old = tiles, !old.isEmpty else { return }
        isShuffling = true
        Task {
            defer { isShuffling = false }
            let new = ExploreOrder.shuffle()
            let sorted = ExploreOrder.sorted(old, seed: new, position: \.position)
            await readFirst(sorted, WallLayout(photos: sorted.map(\.photo), width: size.width), height: size.height)
            // The collection or the window may have changed in the meantime.
            let latest = ExploreOrder.sorted(tiles ?? old, seed: new, position: \.position)
            withAnimation(Movement.wallShuffled(reduceMotion: reduceMotion)) {
                (seed, tiles, layout) = (new, latest, WallLayout(photos: latest.map(\.photo), width: size.width))
            }
        }
    }

    /// Looked up again, in case the item has just been deleted.
    private func show(_ tile: WallTile) {
        let id = tile.id
        if let item = try? context.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.persistentModelID == id })).first { open(item) }
    }
}
