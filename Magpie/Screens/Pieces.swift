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
            .foregroundStyle(Theme.Colors.paper)
            .padding(.horizontal, Theme.Space.xl)
            .frame(height: Theme.Size.button)
            .background(Theme.Colors.ink)
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.8 : 1)
            .contentShape(.rect)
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
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            Color.clear
            if let image {
                Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFit()
            }
        }
        .task(id: file) {
            image = ImageCache.shared.cached(file, size)
            if image == nil { image = await ImageCache.shared.load(file, size) }
        }
    }
}

/// Keeps recently shown images in memory. macOS empties it when memory runs short.
final class ImageCache: @unchecked Sendable {
    static let shared = ImageCache()

    // NSCache is safe to use from any thread.
    private let images = NSCache<NSString, CGImage>()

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
