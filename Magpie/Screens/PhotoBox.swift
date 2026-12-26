import SwiftUI

/// Where the photos on the first add page sit: one centered row, with a line of text under it.
struct FindPlaces: Equatable {
    /// How many photos show. The rest are counted at the end of the row.
    static let most = 5
    static let gap = Theme.Space.m
    /// Beside five photos, for "+ 12 more".
    static let moreWidth: CGFloat = 72

    let photos: [CGRect]
    /// Where the count goes, when some don't show.
    let more: CGRect?
    let hint: CGRect

    /// `shapes` are every photo's width over its height, in order.
    init(shapes: [CGFloat], in box: CGSize) {
        let shown = shapes.prefix(Self.most)
        let hasMore = shapes.count > shown.count
        let gaps = Self.gap * CGFloat(max(shown.count - 1, 0))
        let room = box.width - 2 * Theme.Space.m - gaps - (hasMore ? Self.gap + Self.moreWidth : 0)
        func fit(_ shape: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGSize {
            shape > width / height ? CGSize(width: width, height: width / shape) : CGSize(width: height * shape, height: height)
        }
        // Up to three have the height of one photo by itself, or less to fit. From four on, each has a square of its own.
        var sizes = shown.map { fit($0, box.width / 2, box.height * 0.77) }
        var slots = sizes.map(\.width)
        if shown.count > 3 {
            let side = min(Theme.Size.findTile, room / CGFloat(shown.count))
            sizes = shown.map { fit($0, side, side) }
            slots = shown.map { _ in side }
        } else if slots.reduce(0, +) > room {
            let scale = room / slots.reduce(0, +)
            sizes = sizes.map { CGSize(width: $0.width * scale, height: $0.height * scale) }
            slots = sizes.map(\.width)
        }
        let height = shown.count > 3 ? slots[0] : sizes.map(\.height).max() ?? 0
        let width = slots.reduce(0, +) + gaps + (hasMore ? Self.gap + Self.moreWidth : 0)
        let top = (box.height - height - Theme.Space.s - Theme.Size.hintLine) / 2
        var x = (box.width - width) / 2
        var frames: [CGRect] = []
        for (size, slot) in zip(sizes, slots) {
            frames.append(CGRect(x: x + (slot - size.width) / 2, y: top + (height - size.height) / 2, width: size.width, height: size.height))
            x += slot + Self.gap
        }
        photos = frames
        more = hasMore ? CGRect(x: x, y: top, width: Self.moreWidth, height: height) : nil
        hint = CGRect(x: 0, y: top + height + Theme.Space.s, width: box.width, height: Theme.Size.hintLine)
    }

    /// The place nearest a photo that's being dragged.
    func nearest(to x: CGFloat) -> Int { photos.indices.min { abs(photos[$0].midX - x) < abs(photos[$1].midX - x) } ?? 0 }
}

/// The box on the first add page. The magpie looks up at the link until there's a photo, then peeks out from behind the
/// box's left side for as long as there is one.
struct PhotoBox: View {
    let find: NewFind
    let isTarget: Bool
    let choose: () -> Void
    @State private var drag: (id: UUID, start: CGRect, moved: CGSize)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isEmpty = find.photos.isEmpty
        DropArea(text: isEmpty ? "Or drop a photo here" : "", isTarget: isTarget, choose: choose)
            .accessibilityLabel(isEmpty ? "Choose photos" : "Choose more photos")
            .overlay {
                GeometryReader { box in
                    ZStack(alignment: .topLeading) {
                        birds(ground: box.size.height - Theme.Size.line, height: box.size.height)
                        if !isEmpty { photos(in: box.size).transition(.opacity) }
                    }
                }
                .animation(Movement.photoDropped(reduceMotion: reduceMotion), value: isEmpty)
            }
    }

    private func birds(ground: CGFloat, height: CGFloat) -> some View {
        let isEmpty = find.photos.isEmpty
        return ZStack(alignment: .topLeading) {
            Bird.lookingUp.view(feet: CGPoint(x: Bird.lookingUpX, y: ground), blinks: isEmpty).opacity(isEmpty ? 1 : 0)
                .animation(Movement.magpieLeaving(reduceMotion: reduceMotion), value: isEmpty)
            // Cut off at the box's edge, as if the box were solid. It starts out of sight behind it.
            Bird.peeking.view(feet: CGPoint(x: Bird.peekingRoom + Theme.Size.line + (isEmpty ? Bird.peekingRoom : Bird.peekingX), y: ground), blinks: !isEmpty)
                .frame(width: Bird.peekingRoom, height: height + Theme.Space.s, alignment: .topLeading)
                .clipped()
                .offset(x: -Bird.peekingRoom - Theme.Size.line)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Photos

    /// The order as it looks while dragging, with the others moved aside.
    private func order(in box: CGSize) -> [NewFind.Photo] {
        var order = find.photos
        guard let drag, let from = order.firstIndex(where: { $0.id == drag.id }) else { return order }
        order.insert(order.remove(at: from), at: target(of: drag.start.midX + drag.moved.width, in: box))
        return order
    }

    private func target(of x: CGFloat, in box: CGSize) -> Int { FindPlaces(shapes: find.photos.map(\.shape), in: box).nearest(to: x) }

    private func photos(in box: CGSize) -> some View {
        let order = order(in: box)
        let places = FindPlaces(shapes: order.map(\.shape), in: box)
        let hidden = order.count - places.photos.count
        return ZStack(alignment: .topLeading) {
            ForEach(Array(zip(order, places.photos).enumerated()), id: \.element.0.id) { index, pair in
                let (photo, place) = pair
                let lifted = drag?.id == photo.id ? drag : nil
                let frame = lifted.map { $0.start.offsetBy(dx: $0.moved.width, dy: $0.moved.height) } ?? place
                tile(photo, index, frame.size, in: box, start: place)
                    .scaleEffect(lifted == nil ? 1 : Movement.liftedScale(reduceMotion: reduceMotion))
                    .opacity(lifted == nil ? 1 : 0.9)
                    .offset(x: frame.minX, y: frame.minY)
                    .zIndex(lifted == nil ? 0 : 1)
                    // The dragged photo follows the pointer exactly. The others glide.
                    .animation(lifted == nil ? Movement.photosMakingRoom(reduceMotion: reduceMotion) : nil, value: order.map(\.id))
                    .transition(.opacity)
            }
            if let more = places.more {
                Text("+ \(hidden) more")
                    .frame(width: more.width, height: more.height, alignment: .leading)
                    .offset(x: more.minX, y: more.minY)
                    .allowsHitTesting(false)
                    .accessibilityLabel("\(hidden) more photo\(hidden == 1 ? "" : "s")")
            }
            Text("Drop more photos, or paste a link")
                .frame(width: places.hint.width, height: places.hint.height)
                .offset(y: places.hint.minY)
                .allowsHitTesting(false)
        }
        .font(Theme.Fonts.control)
        .foregroundStyle(Theme.Colors.inkSoft)
        .lineLimit(1)
        .coordinateSpace(.named("find"))
    }

    private func tile(_ photo: NewFind.Photo, _ index: Int, _ size: CGSize, in box: CGSize, start: CGRect) -> some View {
        let last = min(find.photos.count, FindPlaces.most) - 1
        let isWorking = find.isRemovingBackground(of: photo)
        return Image(photo.image, scale: 1, label: Text(index == 0 ? "Photo 1, main" : "Photo \(index + 1)"))
            .resizable().interpolation(.high)
            .frame(width: size.width, height: size.height)
            .background(Theme.Colors.tile)
            .opacity(isWorking ? Theme.Size.workingOpacity : 1)
            .problemOutline(find.photoProblems[photo.id]?.message)
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 5, coordinateSpace: .named("find"))
                .onChanged { drag = (photo.id, drag?.id == photo.id ? drag!.start : start, $0.translation) }
                .onEnded { value in
                    find.move(photo, to: target(of: (drag?.start ?? start).midX + value.translation.width, in: box))
                    drag = nil
                })
            .accessibilityActions {
                if index > 0 { Button("Make main photo") { find.move(photo, to: 0) } }
                if index > 0 { Button("Move left") { find.move(photo, to: index - 1) } }
                if index < last { Button("Move right") { find.move(photo, to: index + 1) } }
            }
            .overlay(alignment: .topTrailing) {
                Button { if isWorking { find.stopRemovingBackground(of: photo) } else { find.remove(photo) } } label: { PhotoMark(image: photo.image, tile: size, isDimmed: isWorking) }
                    .quiet()
                    .help(isWorking ? "Stop removing the background" : "Remove photo")
                    .accessibilityLabel(isWorking ? "Stop removing the background" : "Remove photo \(index + 1)")
            }
            .overlay(alignment: .topLeading) {
                BackgroundMark(isWorking ? .working : photo.original == nil ? .ready : .done, image: photo.image, isClear: photo.isClear, tile: size) {
                    find.removeBackground(of: photo)
                } bringBack: { find.bringBack(photo) }
                    .accessibilityValue("Photo \(index + 1)")
            }
    }
}

/// A pose of the magpie, placed by its feet. To change a pose, replace its drawing and the numbers beside it.
struct Bird {
    let image: NSImage?
    /// In the drawing's own units.
    let size: CGSize
    let feet: CGPoint
    let eye: CGPoint
    let tilt: Angle
    private static let eyeRadius: CGFloat = 9.5

    static let lookingUp = Bird("CuriousMagpie", size: CGSize(width: 236, height: 246), feet: CGPoint(x: 172, y: 234), eye: CGPoint(x: 173, y: 51.5), tilt: .degrees(-36))
    static let peeking = Bird("PeekingMagpie", size: CGSize(width: 290, height: 246), feet: CGPoint(x: 112, y: 234), eye: CGPoint(x: 93.4, y: 53.2), tilt: .degrees(14))
    /// From the box's left edge, which leaves the tail just outside it.
    static let lookingUpX: CGFloat = 91
    static let peekingX: CGFloat = -9
    /// The space it peeks out into, left of the box.
    static let peekingRoom: CGFloat = 100

    private init(_ name: String, size: CGSize, feet: CGPoint, eye: CGPoint, tilt: Angle) {
        image = NSImage(named: name) ?? Bundle.main.url(forResource: name, withExtension: "svg").flatMap(NSImage.init(contentsOf:))
        (self.size, self.feet, self.eye, self.tilt) = (size, feet, eye, tilt)
    }

    @ViewBuilder func view(feet spot: CGPoint, blinks: Bool) -> some View {
        if let image {
            let scale = Theme.Size.addBird / size.height
            Image(nsImage: image).resizable()
                .frame(width: size.width * scale, height: size.height * scale)
                .overlay {
                    BlinkingEye(isOn: blinks, radius: Self.eyeRadius * scale, tilt: tilt).position(x: eye.x * scale, y: eye.y * scale)
                }
                .offset(x: spot.x - feet.x * scale, y: spot.y - feet.y * scale)
        }
    }
}
