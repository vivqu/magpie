import AppKit
import SwiftUI

/// The magpie in parts, so its head can tilt and its body can lean. With nothing in the pose, it's the drawing as it is.
struct MagpiePose: Equatable {
    /// How far it leans forward from its feet, in degrees. Its body, tail and the tops of its legs go together.
    var lean = 0.0
    /// How far its head tilts, in degrees. Less than 0 is up.
    var head = 0.0
    /// Where it looks: -1 is up, 1 is down.
    var gaze = 0.0
    /// From 0 to 1, when its eye is shut.
    var shut = 0.0

    /// On the loading screen, some seconds after it opened: it looks up at the tiles, blinks once and keeps looking.
    static func lookingUp(at time: Double) -> MagpiePose {
        let up = ease((time - 0.2) / 0.4)
        return MagpiePose(head: -34 * up, gaze: -0.6 * up, shut: blink(time, at: 1.5))
    }
    /// Nothing moves after this many seconds.
    static let lookedUp = 1.7

    /// When a search finds nothing: it leans over the empty spot, looks up, and looks again. It goes round every six seconds.
    static func searching(at seconds: Double) -> MagpiePose {
        let time = max(0, seconds).truncatingRemainder(dividingBy: 6)
        func leaning(_ from: Double, _ to: Double) -> Double { ease((time - from) / 0.35) - ease((time - to) / 0.35) }
        let over = leaning(0.5, 2.7) + leaning(3.4, 5.2)
        return MagpiePose(lean: 24 * over, head: 15 * over, gaze: 0.7 * over, shut: [1.7, 3, 4.3].map { blink(time, at: $0) }.max() ?? 0)
    }
    /// While there's nothing in the collection: it stands still and looks down.
    static let lookingDown = MagpiePose(lean: 10, head: 26, gaze: 1)

    /// How it stands over the empty spot with Reduce Motion on.
    static let leaningOver = searching(at: 1.5)

    private static func ease(_ part: Double) -> Double {
        let part = min(max(part, 0), 1)
        return part * part * (3 - 2 * part)
    }

    private static func blink(_ time: Double, at moment: Double) -> Double { max(0, 1 - abs(time - moment - 0.075) / 0.075) }
}

struct PosedMagpie: View {
    let pose: MagpiePose
    /// The height of the whole drawing.
    let height: CGFloat
    /// Draws the dashed spot in front of it.
    var hasSpot = false
    /// Leaning forward, its beak goes past the edge of the drawing.
    private var width: CGFloat { hasSpot ? Self.spot.maxX + 3 : Self.picture.width + (pose.lean > 0 ? 16 : 0) }

    private static let picture = CGSize(width: 276, height: 244)
    private static func part(_ name: String) -> NSImage? {
        NSImage(named: name) ?? Bundle.main.url(forResource: name, withExtension: "svg").flatMap(NSImage.init(contentsOf:))
    }
    private static let body = part("MagpieBody"), head = part("MagpieHead")
    /// Where each leg leaves the body, its ankle, and its toes from there.
    private static let legs: [(hip: CGPoint, ankle: CGPoint, toes: [CGPoint])] = [
        (CGPoint(x: 146, y: 186), CGPoint(x: 148, y: 231), [CGPoint(x: 13, y: 3), CGPoint(x: -11, y: 6)]),
        (CGPoint(x: 180, y: 180), CGPoint(x: 187, y: 228), [CGPoint(x: 14, y: 2), CGPoint(x: -10, y: 6)]),
    ]
    private static let feet = CGPoint(x: 166, y: 229), neck = CGPoint(x: 196, y: 84), eye = CGPoint(x: 208, y: 60)
    private static let spot = CGRect(x: 276, y: 222, width: 84, height: 18)

    var body: some View {
        let scale = height / Self.picture.height
        Canvas { context, _ in
            context.scaleBy(x: scale, y: scale)
            if hasSpot {
                context.stroke(Path(ellipseIn: Self.spot), with: .color(Theme.Colors.edge), style: StrokeStyle(lineWidth: 5, dash: [13, 10]))
            }
            let lean = Self.turn(pose.lean, around: Self.feet)
            let legs = Path { path in
                for leg in Self.legs {
                    path.move(to: leg.hip.applying(lean))
                    path.addLine(to: leg.ankle)
                    for toe in leg.toes {
                        path.move(to: leg.ankle)
                        path.addLine(to: CGPoint(x: leg.ankle.x + toe.x, y: leg.ankle.y + toe.y))
                    }
                }
            }
            context.stroke(legs, with: .color(Theme.Colors.ink), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            let whole = CGRect(origin: .zero, size: Self.picture)
            context.concatenate(lean)
            if let body = Self.body { context.draw(Image(nsImage: body), in: whole) }
            context.concatenate(Self.turn(pose.head, around: Self.neck))
            if let head = Self.head { context.draw(Image(nsImage: head), in: whole) }
            context.translateBy(x: Self.eye.x, y: Self.eye.y)
            context.scaleBy(x: 1, y: max(0.1, 1 - pose.shut))
            func circle(_ radius: CGFloat) -> CGRect { CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2) }
            context.fill(Path(ellipseIn: circle(8.6)), with: .color(Theme.Colors.paper))
            context.fill(Path(ellipseIn: circle(4.5).offsetBy(dx: 2.4, dy: 2.4 * pose.gaze)), with: .color(Theme.Colors.ink))
        }
        .frame(width: width * scale, height: height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static func turn(_ degrees: Double, around point: CGPoint) -> CGAffineTransform {
        CGAffineTransform(translationX: point.x, y: point.y).rotated(by: degrees * .pi / 180).translatedBy(x: -point.x, y: -point.y)
    }
}

/// In front of the tiles while the app is loading.
struct LoadingMagpie: View {
    @State private var began = Date.now
    @State private var isDone = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion || isDone)) { time in
            PosedMagpie(pose: reduceMotion ? MagpiePose() : .lookingUp(at: isDone ? MagpiePose.lookedUp : time.date.timeIntervalSince(began)),
                        height: Theme.Size.loadingBird)
        }
        .onAppear { began = .now }
        .task {
            try? await Task.sleep(for: .seconds(MagpiePose.lookedUp))
            isDone = true
        }
    }
}

/// On the screens of an empty collection. It only blinks, now and then.
struct WaitingMagpie: View {
    /// It doesn't blink while its screen is hidden.
    var isShowing = true
    @State private var shut = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Drawing(shut: shut).task(id: isShowing && !reduceMotion) {
            shut = 0
            if isShowing, !reduceMotion { await Blink.keepOn($shut) }
        }
    }

    private struct Drawing: View, Animatable {
        nonisolated var shut: Double
        nonisolated var animatableData: Double {
            get { shut }
            set { shut = newValue }
        }

        var body: some View {
            var pose = MagpiePose.lookingDown
            pose.shut = shut
            return PosedMagpie(pose: pose, height: Theme.Size.emptyBird)
        }
    }
}

/// What All shows when a search finds nothing.
struct NothingFound: View {
    static let text = "Nothing collected yet."
    /// It stands still while All is hidden.
    var isShowing = true
    @State private var began = Date.now
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: Theme.Space.l) {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion || !isShowing)) { time in
                PosedMagpie(pose: reduceMotion ? .leaningOver : .searching(at: time.date.timeIntervalSince(began)), height: Theme.Size.searchBird, hasSpot: true)
            }
            Text(Self.text).font(Theme.Fonts.body).foregroundStyle(Theme.Colors.inkSoft)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { began = .now }
    }
}
