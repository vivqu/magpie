import AppKit
import SwiftUI

/// One short walk along the line, and the rest after it.
struct Walk {
    /// How the magpie stands at one moment. Places are in points along the line.
    struct Pose: Equatable {
        /// The left foot of the drawing, then the right.
        var feet: [Double]
        /// From 0 to 1, how far each foot is off the line.
        var lifts = [0.0, 0.0]
        /// 1 when it faces right, -1 when it faces left, and in between while it turns.
        var facing: Double
        /// Where it looks: -1 is behind it, 1 is ahead.
        var gaze = 1.0
        /// From 0 to 1, when its eye is shut.
        var shut = 0.0

        var body: Double { (feet[0] + feet[1]) / 2 }
    }

    let from: Double
    let to: Double
    /// Which way it faced before.
    let faced: Double
    let steps: Int
    let stepTime: Double
    let rest: Double
    /// When it blinks and when it looks behind it, in seconds into the rest.
    let blinks: [Double]
    let look: ClosedRange<Double>?

    static let turnTime = 0.25
    private static let stride = 5.0

    private var direction: Double { to < from ? -1 : 1 }
    private var turn: Double { direction == faced ? 0 : Self.turnTime }
    /// The last step brings the other foot along.
    private var walking: Double { Double(steps + 1) * stepTime }
    var duration: Double { turn + walking + rest }
    var ends: Double { direction }

    /// A few steps to somewhere else, at its own pace.
    static func next(from place: Double, facing: Double, room: Double, using random: inout some RandomNumberGenerator) -> Walk {
        let count = Int.random(in: 3...9, using: &random)
        let canGo = [-1.0, 1.0].filter { (0...room).contains(place + $0 * Double(count) * stride) }
        let direction = canGo.randomElement(using: &random) ?? (place > room / 2 ? -1 : 1)
        let to = min(max(place + direction * Double(count) * stride, 0), room)
        let rest = Double.random(in: 1.8...5.5, using: &random)
        let look = Double.random(in: 0.4...0.8, using: &random)
        return Walk(from: place, to: to, faced: facing, steps: count, stepTime: .random(in: 0.34...0.5, using: &random), rest: rest,
                    blinks: rest > 3 ? [0.3, rest * 0.75] : [rest * 0.6], look: Bool.random(using: &random) ? look...(look + rest * 0.4) : nil)
    }

    func pose(at seconds: Double) -> Pose {
        func ease(_ x: Double) -> Double { let x = min(max(x, 0), 1); return x * x * (3 - 2 * x) }
        if seconds < turn { return Pose(feet: [from, from], facing: faced + (direction - faced) * ease(seconds / turn)) }
        let time = seconds - turn
        guard time < walking else {
            let resting = time - walking
            var pose = Pose(feet: [to, to], facing: direction)
            if let look { pose.gaze = 1 - 2 * (ease((resting - look.lowerBound) / 0.15) - ease((resting - look.upperBound) / 0.15)) }
            pose.shut = blinks.map { max(0, 1 - abs(resting - $0) / (Blink.time / 2)) }.max() ?? 0
            return pose
        }
        let stride = (to - from) / Double(steps)
        let step = min(Int(max(time, 0) / stepTime), steps)
        /// Where a foot is once some steps are done. The first is taken by the foot in front.
        func place(_ foot: Int, after done: Int) -> Double {
            let last = done - ((done + foot) % 2 == 0 ? 0 : 1)
            return from + stride * Double(min(max(last, 0), steps))
        }
        let part = ease((time - Double(step) * stepTime) / (stepTime * 0.8))
        let feet = [0, 1].map { place($0, after: step) + (place($0, after: step + 1) - place($0, after: step)) * part }
        let lifts = [0, 1].map { place($0, after: step) == place($0, after: step + 1) ? 0 : sin(part * .pi) }
        return Pose(feet: feet, lifts: lifts, facing: direction)
    }
}

/// A small magpie that shuffles along a line in Settings, as if it waits on a wire. It has nothing to say or to click.
struct WalkingMagpie: View {
    @State private var walk: Walk?
    @State private var began = Date.now
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let start = Walk.Pose(feet: [170, 170], facing: -1)
    static var width: Double { Theme.Size.walkingBird * Drawing.size.width / Drawing.size.height }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: walk == nil || reduceMotion)) { time in
            Drawing(pose: reduceMotion ? Self.start : walk?.pose(at: time.date.timeIntervalSince(began)) ?? Self.start)
        }
        .frame(width: Theme.Size.walkingRoom, height: Theme.Size.walkingBird)
        // Its feet are on the line.
        .alignmentGuide(.top) { $0.height }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: reduceMotion) {
            guard !reduceMotion else { return }
            var random = SystemRandomNumberGenerator()
            var (place, facing) = (Self.start.body, Self.start.facing)
            guard (try? await Task.sleep(for: .seconds(1.5))) != nil else { return }
            while !Task.isCancelled {
                let next = Walk.next(from: place, facing: facing, room: Theme.Size.walkingRoom - Self.width, using: &random)
                (walk, began) = (next, .now)
                guard (try? await Task.sleep(for: .seconds(next.duration))) != nil else { return }
                (place, facing) = (next.to, next.ends)
            }
        }
    }

    struct Drawing: View {
        let pose: Walk.Pose

        /// The drawing's own size, down to its feet.
        static let size = CGSize(width: 276, height: 235)
        private static let picture = CGSize(width: 276, height: 244)
        private static let bird = NSImage(named: "WalkingMagpie") ?? Bundle.main.url(forResource: "WalkingMagpie", withExtension: "svg").flatMap(NSImage.init(contentsOf:))
        /// Where each leg leaves the body, its ankle, and its toes from there.
        private static let legs: [(hip: CGPoint, ankle: CGPoint, toes: [CGPoint])] = [
            (CGPoint(x: 146, y: 190), CGPoint(x: 148.5, y: 231), [CGPoint(x: 13.5, y: 1), CGPoint(x: -10.5, y: 3)]),
            (CGPoint(x: 178.5, y: 180), CGPoint(x: 188, y: 229), [CGPoint(x: 13, y: 2), CGPoint(x: -10.5, y: 4)]),
        ]

        var body: some View {
            Canvas { context, _ in
                let scale = Theme.Size.walkingBird / Self.size.height
                let middle = Self.size.width / 2
                context.translateBy(x: pose.body + middle * scale, y: 0)
                // Never thinner than this while it turns.
                let facing = abs(pose.facing) < 0.15 ? (pose.facing < 0 ? -0.15 : 0.15) : pose.facing
                context.scaleBy(x: scale * facing, y: scale)
                context.translateBy(x: -middle, y: 0)
                for (index, leg) in Self.legs.enumerated() {
                    let ahead = (pose.feet[index] - pose.body) * (pose.facing < 0 ? -1 : 1) / scale
                    let ankle = CGPoint(x: leg.ankle.x + ahead, y: leg.ankle.y - pose.lifts[index] * 14)
                    let line = Path { path in
                        path.move(to: leg.hip)
                        path.addLine(to: ankle)
                        for toe in leg.toes {
                            path.move(to: ankle)
                            path.addLine(to: CGPoint(x: ankle.x + toe.x, y: ankle.y + toe.y))
                        }
                    }
                    context.stroke(line, with: .color(Theme.Colors.ink), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                }
                // The body dips a little as a foot comes down.
                context.translateBy(x: 0, y: 2 * (pose.lifts.max() ?? 0))
                if let bird = Self.bird { context.draw(Image(nsImage: bird), in: CGRect(origin: .zero, size: Self.picture)) }
                context.translateBy(x: 205, y: 60)
                context.scaleBy(x: 1, y: max(0.12, 1 - pose.shut))
                context.fill(Path(ellipseIn: CGRect(x: -8.5, y: -8.5, width: 17, height: 17)), with: .color(Theme.Colors.paper))
                context.fill(Path(ellipseIn: CGRect(x: -4 + 3 * pose.gaze, y: -4, width: 8, height: 8)), with: .color(Theme.Colors.ink))
            }
        }
    }
}
