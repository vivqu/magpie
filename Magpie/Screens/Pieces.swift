import SwiftUI

struct RowLine: View {
    var body: some View {
        Theme.Colors.line.frame(height: Theme.Size.line)
    }
}

struct TagLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Theme.Fonts.tag)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .border(Theme.Colors.ink, width: Theme.Size.line)
    }
}

/// The one solid button on a screen.
struct SolidButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.Fonts.body)
            .foregroundStyle(isEnabled ? Theme.Colors.paper : Theme.Colors.inkSoft)
            .padding(.horizontal, Theme.Space.xl)
            .frame(height: Theme.Size.button)
            .background(isEnabled ? Theme.Colors.ink : Theme.Colors.paper)
            .border(isEnabled ? Theme.Colors.ink : Theme.Colors.line, width: Theme.Size.line)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(.rect)
    }
}

struct OutlineButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.Fonts.body)
            .foregroundStyle(Theme.Colors.ink)
            .padding(.horizontal, Theme.Space.xl)
            .frame(height: Theme.Size.button)
            .border(Theme.Colors.ink, width: Theme.Size.line)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(.rect)
    }
}

/// Stands in for a value that's still being read.
struct WaitingBar: View {
    let width: CGFloat

    var body: some View {
        Theme.Colors.imageArea.frame(width: width, height: Theme.Size.waitingBar)
            .accessibilityElement()
            .accessibilityLabel("Reading")
    }
}

/// A dashed area for dropping a photo. Clicking it chooses a file.
struct DropArea: View {
    let text: String
    let isTarget: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            Text(text).font(Theme.Fonts.body)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay {
                    Rectangle().strokeBorder(isTarget ? Theme.Colors.ink : Theme.Colors.edge,
                                             style: StrokeStyle(lineWidth: Theme.Size.line, dash: [4, 3]))
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

struct TextButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.Fonts.body)
            .foregroundStyle(Theme.Colors.ink)
            .padding(.horizontal, Theme.Space.l)
            .frame(height: Theme.Size.button)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(.rect)
    }
}

/// Holds the space of an image that hasn't been found yet, drawn like the empty boxes in the mocks.
struct MissingImage: View {
    var body: some View {
        Theme.Colors.tile
            .overlay {
                GeometryReader { proxy in
                    Path { path in
                        path.move(to: .zero)
                        path.addLine(to: CGPoint(x: proxy.size.width, y: proxy.size.height))
                        path.move(to: CGPoint(x: proxy.size.width, y: 0))
                        path.addLine(to: CGPoint(x: 0, y: proxy.size.height))
                    }
                    .stroke(Theme.Colors.line, lineWidth: Theme.Size.line)
                }
            }
            .accessibilityHidden(true)
    }
}

/// Shows a saved image, read away from the main thread and never stretched.
struct StoredImage: View {
    enum Size { case small, full }

    let file: String
    var size = Size.small
    /// Covers its whole space, cutting off what doesn't fit.
    var fills = false
    @State private var image: CGImage?
    @State private var isMissing = false

    var body: some View {
        ZStack {
            if isMissing { MissingImage() } else { Color.clear }
            if let image {
                Image(decorative: image, scale: 1).resizable().interpolation(.high).aspectRatio(contentMode: fills ? .fill : .fit)
            }
        }
        // Tried again when a missing photo arrives.
        .task(id: "\(file) \(ImageCache.arrivals.count)") {
            image = ImageCache.shared.cached(file, size)
            if image == nil { image = await ImageCache.shared.load(file, size) }
            isMissing = image == nil && !Task.isCancelled
        }
    }
}

/// Keeps recently shown images in memory. macOS empties it when memory runs short.
final class ImageCache: @unchecked Sendable {
    static let shared = ImageCache()

    // NSCache is safe to use from any thread.
    private let images = NSCache<NSString, CGImage>()

    /// Counts photos put back while the app is open, so tiles waiting for one look again.
    @MainActor static let arrivals = Arrivals()

    @MainActor @Observable final class Arrivals { fileprivate(set) var count = 0 }

    @MainActor static func photoArrived() { arrivals.count += 1 }

    private init() { images.totalCostLimit = 300_000_000 }

    private func key(_ file: String, _ size: StoredImage.Size) -> NSString { "\(size)/\(file)" as NSString }

    func cached(_ file: String, _ size: StoredImage.Size) -> CGImage? {
        images.object(forKey: key(file, size))
    }

    @concurrent func load(_ file: String, _ size: StoredImage.Size) async -> CGImage? {
        guard !Task.isCancelled, let image = ImageFiles.shared.load(file, small: size == .small) else { return nil }
        images.setObject(image, forKey: key(file, size), cost: image.bytesPerRow * image.height)
        return image
    }
}
