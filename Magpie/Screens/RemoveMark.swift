import SwiftUI

/// A fine × over the corner of a small photo, with nothing behind it.
/// It's dark over anything light and white over anything dark.
struct RemoveMark: View {
    /// Only the first is used when both are given.
    private var image: CGImage?
    private var file = ""
    private var tile = Theme.Size.photoTile
    /// The part of the drawing area that a dark photo covers. Beside a narrow photo, the light tile shows.
    @State private var dark = CGRect.zero
    @State private var isHovering = false

    init(file: String) { self.file = file }

    /// For a photo that isn't in the collection yet, filling a tile of its own shape.
    init(image: CGImage, tile: CGSize) { (self.image, self.tile) = (image, tile) }

    var body: some View {
        let style = StrokeStyle(lineWidth: isHovering ? Theme.Size.removeLineHover : Theme.Size.removeLine, lineCap: .round)
        let area = CGRect(origin: .zero, size: Self.area)
        Canvas { context, _ in
            let side = Theme.Size.removeMark
            let box = CGRect(x: area.maxX - Theme.Size.removeInset - side, y: Theme.Size.removeInset, width: side, height: side)
            let cross = Path { path in
                path.move(to: CGPoint(x: box.minX, y: box.minY))
                path.addLine(to: CGPoint(x: box.maxX, y: box.maxY))
                path.move(to: CGPoint(x: box.maxX, y: box.minY))
                path.addLine(to: CGPoint(x: box.minX, y: box.maxY))
            }
            context.drawLayer { layer in
                layer.clip(to: Path(dark), options: .inverse)
                layer.stroke(cross, with: .color(Theme.Colors.ink), style: style)
            }
            context.drawLayer { layer in
                layer.clip(to: Path(dark))
                layer.stroke(cross, with: .color(Theme.Colors.paper), style: style)
            }
        }
        .frame(width: area.width, height: area.height)
        .contentShape(.rect)
        .onHover { isHovering = $0 }
        .task(id: "\(file) \(image == nil ? ImageCache.arrivals.count : 0) \(tile)") {
            var image = image ?? ImageCache.shared.cached(file, .small)
            if image == nil { image = await ImageCache.shared.load(file, .small) }
            dark = image.map { Self.darkPart($0, in: tile) } ?? .zero
        }
    }

    nonisolated private static var area: CGSize { CGSize(width: Theme.Size.removeArea, height: Theme.Size.removeArea) }

    /// Where a dark photo is under the ×, measured from the top left of the click area. Empty when it's light there.
    nonisolated static func darkPart(_ image: CGImage, in tile: CGSize = Theme.Size.photoTile) -> CGRect {
        let side = Theme.Size.removeMark
        // The photo as the tile shows it, whole and centered.
        let scale = min(tile.width / CGFloat(image.width), tile.height / CGFloat(image.height))
        let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
        let photo = CGRect(x: (tile.width - size.width) / 2, y: (tile.height - size.height) / 2, width: size.width, height: size.height)
        let mark = CGRect(x: tile.width - Theme.Size.removeInset - side, y: Theme.Size.removeInset, width: side, height: side)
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
        return photo.offsetBy(dx: area.width - tile.width, dy: 0)
    }
}
