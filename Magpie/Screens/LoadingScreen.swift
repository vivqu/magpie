import SwiftUI

/// The six photos beside the magpie. They're written down each time the app opens, so the next opening can show
/// them before the collection itself is ready.
nonisolated enum LoadingPhotos {
    private static let file = Storage.folder.appending(path: "Loading photos.json")

    struct Entry: Codable, Equatable, Sendable {
        let file: String
        /// True for a picture without a background, which is shown whole with room around it.
        let isSpaced: Bool
    }

    static func saved() -> [Entry] {
        ((try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? [])
            .filter { FileManager.default.fileExists(atPath: ImageFiles.shared.small($0.file).path) }
    }

    /// Roughly square photos first, because they fit the tiles with the least cut off.
    static func pick(from tiles: [WallTile]) -> [Entry] {
        let isSquare = { (tile: WallTile) in (0.9...1.4).contains(tile.photo.shape) }
        return (tiles.filter(isSquare) + tiles.filter { !isSquare($0) }).prefix(6).map { Entry(file: $0.photo.file, isSpaced: $0.fit == .spaced) }
    }

    static func save(_ files: [Entry]) {
        guard files != saved() else { return }
        try? JSONEncoder().encode(files).write(to: file, options: .atomic)
    }
}

/// A small magpie in front of saved items. It's only there while the app is loading.
struct LoadingScreen: View {
    enum Motion: String {
        /// Both columns fade in while they scroll slowly upward.
        case columns
        /// Each item fades in as loading reaches it.
        case items

        /// `-LoadingAnimation columns` shows the other one.
        static var chosen: Motion { UserDefaults.standard.string(forKey: "LoadingAnimation").flatMap(Motion.init) ?? .items }
    }

    /// From 0 to 1.
    let progress: Double
    var motion = Motion.chosen
    @State private var files = LoadingPhotos.saved()
    @State private var hasAppeared = false
    @State private var hasScrolled = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let heights: [[CGFloat]] = [[160, 112, 146], [118, 172, 128]]
    private static let bird = NSImage(named: "LoadingMagpie") ?? Bundle.main.url(forResource: "LoadingMagpie", withExtension: "svg").flatMap(NSImage.init(contentsOf:))

    var body: some View {
        ZStack {
            Theme.Colors.paper
            ZStack(alignment: .topLeading) {
                HStack(alignment: .top, spacing: Theme.Space.m) {
                    column(0)
                    column(1)
                }
                // Photos that arrive while it's moving stay inside their tiles.
                .geometryGroup()
                .offset(y: drift)
                .opacity(motion == .columns && !reduceMotion && !hasAppeared ? 0 : 1)
                if let bird = Self.bird {
                    Image(nsImage: bird).resizable().scaledToFit()
                        .frame(height: Theme.Size.loadingBird)
                        .offset(x: 96, y: 347)
                }
            }
            .frame(width: Theme.Size.loadingTile * 2 + Theme.Space.m, height: 442, alignment: .topLeading)
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeOut(duration: 0.6)) { hasAppeared = true }
            withAnimation(.linear(duration: 6)) { hasScrolled = true }
        }
        .accessibilityElement()
        .accessibilityLabel("Opening your collection")
    }

    private var drift: CGFloat {
        guard motion == .columns, !reduceMotion else { return 0 }
        return hasScrolled ? -Theme.Space.section : Theme.Space.form
    }

    private func column(_ side: Int) -> some View {
        VStack(spacing: Theme.Space.m) {
            ForEach(0..<3, id: \.self) { row in
                let index = row * 2 + side
                ZStack {
                    Theme.Colors.tile
                    if index < files.count {
                        let isSpaced = files[index].isSpaced
                        StoredImage(file: files[index].file, fills: !isSpaced)
                            .padding(isSpaced ? Theme.Size.loadingTile * Theme.Size.tileInset : 0)
                    }
                }
                .frame(width: Theme.Size.loadingTile, height: Self.heights[side][row])
                .clipped()
                .opacity(isShown(index) ? 1 : 0)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: isShown(index))
            }
        }
    }

    private func isShown(_ index: Int) -> Bool {
        motion == .columns || reduceMotion || progress * 6 >= Double(index)
    }
}
