import SwiftUI

/// A fine mark over a top corner of a small photo: a × at the right, and at the left a sparkle or an arrow back.
/// It's dark over anything light and white over anything dark.
struct PhotoMark: View {
    enum Symbol: String {
        case cross, sparkle, back = "arrow.uturn.backward"
        var isLeading: Bool { self != .cross }
    }

    private let symbol: Symbol
    /// Only the first is used when both are given.
    private var image: CGImage?
    private var file = ""
    private var tile = Theme.Size.photoTile
    private let isDimmed: Bool
    /// The part of the drawing area that a dark photo covers. Beside a narrow photo, the light tile shows.
    @State private var dark = CGRect.zero
    @State private var isHovering = false

    init(_ symbol: Symbol = .cross, file: String, isDimmed: Bool = false) { (self.symbol, self.file, self.isDimmed) = (symbol, file, isDimmed) }

    /// For a photo that isn't in the collection yet, filling a tile of its own shape.
    init(_ symbol: Symbol = .cross, image: CGImage, tile: CGSize, isDimmed: Bool = false) {
        (self.symbol, self.image, self.tile, self.isDimmed) = (symbol, image, tile, isDimmed)
    }

    var body: some View {
        let style = StrokeStyle(lineWidth: isHovering ? Theme.Size.removeLineHover : Theme.Size.removeLine, lineCap: .round)
        let area = CGRect(origin: .zero, size: Self.area)
        // A solid shape looks smaller than a cross that reaches into the corners.
        let room = Theme.Size.removeMark + (isHovering ? 4 : 2)
        Canvas { context, _ in
            let side = Theme.Size.removeMark
            let box = CGRect(x: symbol.isLeading ? Theme.Size.removeInset : area.maxX - Theme.Size.removeInset - side, y: Theme.Size.removeInset, width: side, height: side)
            let cross = Path { path in
                path.move(to: CGPoint(x: box.minX, y: box.minY))
                path.addLine(to: CGPoint(x: box.maxX, y: box.maxY))
                path.move(to: CGPoint(x: box.maxX, y: box.minY))
                path.addLine(to: CGPoint(x: box.minX, y: box.maxY))
            }
            func draw(_ layer: GraphicsContext, _ color: Color, edge: Color) {
                guard symbol != .cross else { return layer.stroke(cross, with: .color(color), style: style) }
                var layer = layer
                // A thin edge of the other color, for photos that are busy or neither light nor dark.
                for _ in 0..<3 { layer.addFilter(.shadow(color: edge, radius: 0.8)) }
                var picture = layer.resolve(Image(systemName: symbol.rawValue))
                picture.shading = .color(color)
                let scale = room / max(picture.size.width, picture.size.height)
                let size = CGSize(width: picture.size.width * scale, height: picture.size.height * scale)
                layer.draw(picture, in: CGRect(x: box.midX - size.width / 2, y: box.midY - size.height / 2, width: size.width, height: size.height))
            }
            // A dimmed photo is light, whatever it was.
            let dark = isDimmed ? .zero : dark
            context.drawLayer { layer in
                layer.clip(to: Path(dark), options: .inverse)
                draw(layer, Theme.Colors.ink, edge: Theme.Colors.paper)
            }
            context.drawLayer { layer in
                layer.clip(to: Path(dark))
                draw(layer, Theme.Colors.paper, edge: Theme.Colors.ink)
            }
        }
        .frame(width: area.width, height: area.height)
        .contentShape(.rect)
        .onHover { isHovering = $0 }
        .task(id: "\(file) \(image.map { "\(ObjectIdentifier($0))" } ?? "\(ImageCache.arrivals.count)") \(tile)") {
            var image = image ?? ImageCache.shared.cached(file, .small)
            if image == nil { image = await ImageCache.shared.load(file, .small) }
            dark = image.map { Self.darkPart($0, in: tile, isLeading: symbol.isLeading) } ?? .zero
        }
    }

    nonisolated private static var area: CGSize { CGSize(width: Theme.Size.removeArea, height: Theme.Size.removeArea) }

    /// Where a dark photo is under the mark, measured from the top left of the click area. Empty when it's light there.
    nonisolated static func darkPart(_ image: CGImage, in tile: CGSize = Theme.Size.photoTile, isLeading: Bool = false) -> CGRect {
        let side = Theme.Size.removeMark
        // The photo as the tile shows it, whole and centered.
        let scale = min(tile.width / CGFloat(image.width), tile.height / CGFloat(image.height))
        let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
        let photo = CGRect(x: (tile.width - size.width) / 2, y: (tile.height - size.height) / 2, width: size.width, height: size.height)
        let mark = CGRect(x: isLeading ? Theme.Size.removeInset : tile.width - Theme.Size.removeInset - side, y: Theme.Size.removeInset, width: side, height: side)
        let covered = photo.intersection(mark)
        guard covered.width >= 1, covered.height >= 1 else { return .zero }

        // Averages what's there by drawing it small. Up is positive here.
        let pixels = 8
        guard let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: pixels,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return .zero }
        // The tile shows through a cutout.
        context.setFillColor(gray: 0.93, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: pixels, height: pixels))
        context.interpolationQuality = .high
        context.scaleBy(x: CGFloat(pixels) / covered.width, y: CGFloat(pixels) / covered.height)
        context.translateBy(x: -covered.minX, y: -(tile.height - covered.maxY))
        context.draw(image, in: photo)
        guard let data = context.data else { return .zero }
        let total = UnsafeRawBufferPointer(start: data, count: pixels * pixels).reduce(0) { $0 + Int($1) }
        guard total < pixels * pixels * 128 else { return .zero }
        return photo.offsetBy(dx: isLeading ? 0 : area.width - tile.width, dy: 0)
    }
}

extension View {
    /// A red box around a photo when OpenAI couldn't change it. Pointing at it says why.
    func problemOutline(_ reason: String?) -> some View {
        overlay {
            if reason != nil { Rectangle().strokeBorder(Theme.Colors.problem, lineWidth: Theme.Size.outline).allowsHitTesting(false) }
        }
        .help(reason ?? "")
        .accessibilityHint(reason ?? "")
    }
}

/// The mark at the top left of a small photo. The sparkle removes the photo's background, a ring turns while that's
/// happening, and then an arrow brings the original back. A photo without a background has no sparkle.
struct BackgroundMark: View {
    enum State: Equatable { case ready, working, done }

    let state: State
    let image: CGImage?
    let file: String
    let tile: CGSize
    let remove: () -> Void
    let bringBack: () -> Void
    /// Whether it has no background already. Nil until the photo has been looked at.
    @SwiftUI.State private var isClear: Bool?
    @Environment(\.openSettings) private var openSettings

    init(_ state: State, file: String, remove: @escaping () -> Void, bringBack: @escaping () -> Void) {
        (self.state, image, self.file, tile, self.remove, self.bringBack) = (state, nil, file, Theme.Size.photoTile, remove, bringBack)
        _isClear = SwiftUI.State(initialValue: PhotoCleaner.knownClear(file))
    }

    init(_ state: State, image: CGImage, isClear: Bool, tile: CGSize, remove: @escaping () -> Void, bringBack: @escaping () -> Void) {
        (self.state, self.image, file, self.tile, self.remove, self.bringBack) = (state, image, "", tile, remove, bringBack)
        _isClear = SwiftUI.State(initialValue: isClear)
    }

    var body: some View {
        Group {
            switch state {
            case .working: WorkingRing()
            case .done:
                Button(action: bringBack) { mark(.back) }.quiet().help("Bring back the original").accessibilityLabel("Bring back the original")
            case .ready where isClear == false:
                Button(action: start) { mark(.sparkle) }.quiet().help("Remove background").accessibilityLabel("Remove background")
            case .ready: Color.clear.allowsHitTesting(false)
            }
        }
        .frame(width: Theme.Size.removeArea, height: Theme.Size.removeArea)
        .task(id: "\(file) \(ImageCache.arrivals.count)") {
            guard image == nil else { return }
            isClear = await PhotoCleaner.isClear(file: file)
        }
    }

    @ViewBuilder private func mark(_ symbol: PhotoMark.Symbol) -> some View {
        if let image { PhotoMark(symbol, image: image, tile: tile) } else { PhotoMark(symbol, file: file) }
    }

    private func start() { PhotoCleaner.start(remove, orOpen: openSettings) }
}

extension PhotoCleaner {
    /// Without a key there's nothing to ask with, so this goes to where one is added.
    @MainActor static func start(_ action: () -> Void, orOpen settings: OpenSettingsAction) {
        if hasKey { return action() }
        SettingsTarget.shared.wantsOpenAIKey = true
        settings()
    }
}

/// The box before Upload that has a cover photo made from all the others. The ring turns while that's happening.
struct CoverTile: View {
    let isWorking: Bool
    var problem: String?
    let create: () -> Void
    let stop: () -> Void
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Button { PhotoCleaner.start(create, orOpen: openSettings) } label: {
            VStack(spacing: 0) {
                Group {
                    if isWorking { WorkingRing(label: "Creating cover") } else { Image(systemName: PhotoMark.Symbol.sparkle.rawValue).font(.system(size: Theme.Size.workingRing)) }
                }
                .frame(height: Theme.Size.coverMark)
                Text("Create\ncover").font(Theme.Fonts.caption).multilineTextAlignment(.center).fixedSize()
            }
            .frame(width: Theme.Size.photoTile.width, height: Theme.Size.photoTile.height)
            .overlay { if problem == nil { Rectangle().strokeBorder(Theme.Colors.edge, style: Theme.Size.dashed) } }
            .contentShape(.rect)
        }
        .quiet()
        .disabled(isWorking)
        .problemOutline(problem)
        .help(problem ?? "Create a flat photo of the item from all its photos, with OpenAI")
        .accessibilityLabel("Create cover")
        .overlay(alignment: .topTrailing) {
            if isWorking {
                Button(action: stop) { PhotoMark(file: "") }.quiet().help("Stop creating the cover").accessibilityLabel("Stop creating the cover")
            }
        }
    }
}

/// Turns while OpenAI is working on a photo.
private struct WorkingRing: View {
    var label = "Removing background"
    @State private var isTurned = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Circle().trim(from: 0, to: 0.7)
            .stroke(Theme.Colors.ink, style: StrokeStyle(lineWidth: Theme.Size.removeLine, lineCap: .round))
            .frame(width: Theme.Size.workingRing, height: Theme.Size.workingRing)
            .rotationEffect(.degrees(isTurned ? 360 : 0))
            .animation(Movement.working(reduceMotion: reduceMotion), value: isTurned)
            .onAppear { isTurned = !reduceMotion }
            .accessibilityElement()
            .accessibilityLabel(label)
    }
}
