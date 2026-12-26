import ImageIO
import SwiftUI

/// The box on the first add page. The magpie looks up at the link until a photo is dropped in, then peeks out from
/// behind the box's left side.
struct PhotoBox: View {
    /// The photo that was just dropped in.
    let photo: CGImage?
    let isTarget: Bool
    let choose: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How long a dropped photo stays here before the next page opens.
    static let pause = Duration.seconds(1)

    var body: some View {
        DropArea(text: photo == nil ? "Or drop a photo here" : "", isTarget: isTarget, choose: choose)
            .allowsHitTesting(photo == nil)
            .overlay {
                GeometryReader { box in
                    let place = Self.place(for: photo, in: box.size)
                    let ground = box.size.height - Theme.Size.line
                    ZStack(alignment: .topLeading) {
                        Bird.lookingUp.view(feet: CGPoint(x: Bird.lookingUpX, y: ground)).opacity(photo == nil ? 1 : 0)
                            .animation(Movement.magpieLeaving(reduceMotion: reduceMotion), value: photo == nil)
                        // Cut off at the box's edge, as if the box were solid. It starts out of sight behind it.
                        Bird.peeking.view(feet: CGPoint(x: Bird.peekingRoom + Theme.Size.line + (photo == nil ? Bird.peekingRoom : Bird.peekingX), y: ground))
                            .frame(width: Bird.peekingRoom, height: box.size.height + Theme.Space.s, alignment: .topLeading)
                            .clipped()
                            .offset(x: -Bird.peekingRoom - Theme.Size.line)
                        if let photo {
                            Image(decorative: photo, scale: 1).resizable().interpolation(.high)
                                .frame(width: place.width, height: place.height)
                                .background(Theme.Colors.tile)
                                .offset(x: place.minX, y: place.minY)
                                .transition(.opacity)
                        }
                    }
                }
                .animation(Movement.photoDropped(reduceMotion: reduceMotion), value: photo == nil)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
    }

    /// Whole and centered, up to 77% of the box's height and half its width.
    static func place(for photo: CGImage?, in box: CGSize) -> CGRect {
        guard let photo, photo.width > 0, photo.height > 0 else { return CGRect(x: box.width / 2, y: box.height / 2, width: 0, height: 0) }
        let scale = min(box.height * 0.77 / CGFloat(photo.height), box.width / 2 / CGFloat(photo.width))
        let size = CGSize(width: CGFloat(photo.width) * scale, height: CGFloat(photo.height) * scale)
        return CGRect(x: (box.width - size.width) / 2, y: (box.height - size.height) / 2, width: size.width, height: size.height)
    }

    /// The first photo that can be read, no larger than the box needs.
    @concurrent static func preview(_ photos: [Data]) async -> CGImage? {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceThumbnailMaxPixelSize: 960] as CFDictionary
        for data in photos {
            if let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) {
                return image
            }
        }
        return nil
    }
}

/// A pose of the magpie, placed by its feet. To change a pose, replace its drawing and the numbers beside it.
private struct Bird {
    let image: NSImage?
    /// In the drawing's own units.
    let size: CGSize
    let feet: CGPoint

    static let lookingUp = Bird("CuriousMagpie", size: CGSize(width: 236, height: 246), feet: CGPoint(x: 172, y: 234))
    static let peeking = Bird("PeekingMagpie", size: CGSize(width: 290, height: 246), feet: CGPoint(x: 112, y: 234))
    /// From the box's left edge, which leaves the tail just outside it.
    static let lookingUpX: CGFloat = 91
    static let peekingX: CGFloat = -9
    /// The space it peeks out into, left of the box.
    static let peekingRoom: CGFloat = 100

    private init(_ name: String, size: CGSize, feet: CGPoint) {
        image = NSImage(named: name) ?? Bundle.main.url(forResource: name, withExtension: "svg").flatMap(NSImage.init(contentsOf:))
        (self.size, self.feet) = (size, feet)
    }

    @ViewBuilder func view(feet spot: CGPoint) -> some View {
        if let image {
            let scale = Theme.Size.addBird / size.height
            Image(nsImage: image).resizable()
                .frame(width: size.width * scale, height: size.height * scale)
                .offset(x: spot.x - feet.x * scale, y: spot.y - feet.y * scale)
        }
    }
}
