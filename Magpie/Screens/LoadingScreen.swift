import SwiftUI

/// The photos beside the magpie. They're written down each time the app opens, so the next opening can show them before
/// the collection itself is ready. Six are shown, and the rest stand in for any that are gone or can't be read by then.
nonisolated enum LoadingPhotos {
    static let file = Storage.folder.appending(path: "Loading photos.json")

    struct Entry: Codable, Equatable, Sendable {
        let file: String
        /// True for a picture without a background, which is shown whole with room around it.
        let isSpaced: Bool
    }

    /// Empty when there's no list yet, or it's from another version.
    static func saved(in file: URL = file) -> [Entry] {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
    }

    /// Roughly square photos first, because they fit the tiles with the least cut off.
    static func pick(from tiles: [WallTile]) -> [Entry] {
        let isSquare = { (tile: WallTile) in (0.9...1.4).contains(tile.photo.shape) }
        return (tiles.filter(isSquare) + tiles.filter { !isSquare($0) }).prefix(12).map { Entry(file: $0.photo.file, isSpaced: $0.fit == .spaced) }
    }

    static func save(_ files: [Entry]) {
        guard files != saved() else { return }
        try? JSONEncoder().encode(files).write(to: file, options: .atomic)
    }
}

/// Reads the photos for the loading screen. A tile only exists once its photo is ready to draw, so none is ever empty.
@MainActor @Observable
final class LoadingTiles {
    struct Tile {
        let image: CGImage
        let isSpaced: Bool
    }

    static let count = 6
    private(set) var tiles: [Tile] = []

    /// All at once, so a slow one doesn't hold up the reading of the others.
    func read(_ entries: [LoadingPhotos.Entry], with load: @escaping @Sendable (String) async -> CGImage? = { await ImageCache.shared.load($0, .small) }) async {
        let reads = entries.map { entry in (entry, Task(priority: .userInitiated) { await load(entry.file) }) }
        for (entry, read) in reads {
            guard tiles.count < Self.count, !Task.isCancelled else { read.cancel(); continue }
            if let image = await read.value { tiles.append(Tile(image: image, isSpaced: entry.isSpaced)) }
        }
    }

    /// Whether a tile shows yet: its photo is ready, and its turn has come.
    func isShown(_ index: Int, progress: Double, reduceMotion: Bool) -> Bool {
        index < tiles.count && Movement.isLoadingTileShown(index, progress: progress, reduceMotion: reduceMotion)
    }
}

/// A small magpie in front of saved items. It's only there while the app is loading.
struct LoadingScreen: View {
    /// From 0 to 1.
    let progress: Double
    var appeared: () -> Void = {}
    /// Where the list of photos is.
    var list = LoadingPhotos.file
    /// The tiles come in one by one over this part of the time, and then rest.
    @State private var paced = -1.0

    /// How long the screen stays when the app is ready sooner.
    static let time = Duration.seconds(3)
    /// When a tile may start to fade in. The last one is in with more than half a second to spare.
    static func start(of tile: Int) -> Duration { time * (0.05 + 0.12 * Double(tile)) }
    @State private var photos = LoadingTiles()
    /// Nil until the list has been read, a moment after the screen appears.
    @State private var entries: [LoadingPhotos.Entry]?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let heights: [[CGFloat]] = [[160, 112, 146], [118, 172, 128]]

    var body: some View {
        ZStack {
            Theme.Colors.paper
            if entries?.isEmpty == true {
                // Nothing to look at yet, so only the magpie, in the middle.
                LoadingMagpie()
            } else if entries != nil {
                ZStack(alignment: .topLeading) {
                    HStack(alignment: .top, spacing: Theme.Space.m) {
                        column(0)
                        column(1)
                    }
                    LoadingMagpie().offset(x: 96, y: 347)
                }
                .frame(width: Theme.Size.loadingTile * 2 + Theme.Space.m, height: 442, alignment: .topLeading)
            }
        }
        .ignoresSafeArea()
        .onAppear(perform: appeared)
        .task {
            let saved = await Task.detached { [list] in LoadingPhotos.saved(in: list) }.value
            entries = saved
            await photos.read(saved)
        }
        .task {
            let begin = ContinuousClock.now
            for tile in 0..<6 {
                try? await Task.sleep(until: begin + Self.start(of: tile))
                paced = (Double(tile) + 0.5) / 6
            }
            paced = .infinity
        }
        .accessibilityElement()
        .accessibilityLabel("Opening your collection")
    }

    private func column(_ side: Int) -> some View {
        VStack(spacing: Theme.Space.m) {
            ForEach(0..<3, id: \.self) { row in
                let index = row * 2 + side
                ZStack {
                    Theme.Colors.tile
                    if index < photos.tiles.count {
                        let photo = photos.tiles[index]
                        Image(decorative: photo.image, scale: 1).resizable().interpolation(.high).aspectRatio(contentMode: photo.isSpaced ? .fit : .fill)
                            .padding(photo.isSpaced ? Theme.Size.loadingTile * Theme.Size.tileInset : 0)
                    }
                }
                .frame(width: Theme.Size.loadingTile, height: Self.heights[side][row])
                .clipped()
                .opacity(isShown(index) ? 1 : 0)
                .animation(Movement.loadingFade(reduceMotion: reduceMotion), value: isShown(index))
            }
        }
    }

    private func isShown(_ index: Int) -> Bool {
        photos.isShown(index, progress: min(progress, paced), reduceMotion: reduceMotion)
    }
}
