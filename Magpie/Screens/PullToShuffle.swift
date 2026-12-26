import AppKit
import SwiftUI

/// Pulling the wall down past the top. The Mac's own bounce is too stiff for this: 300 points of pulling move it about 16.
/// So this follows the fingers itself.
struct Pull: Equatable {
    /// One step of a two-finger scroll.
    enum Step: Equatable {
        case began
        /// How far the fingers moved, down and to the side.
        case moved(CGFloat, across: CGFloat = 0)
        case ended, cancelled
        /// The wall going on by itself after the fingers let go.
        case momentum
    }

    struct Answer: Equatable {
        /// True when the scroll view shouldn't get this step.
        var isTaken = false
        var shuffles = false
    }

    /// How far the wall has to come down.
    static let threshold: CGFloat = 50
    /// It gets harder to move the closer it is to this.
    private static let farthest: CGFloat = 110

    private var fingers: CGFloat = 0
    /// Only for fingers that were put down with the wall already at the top. A fast swipe up doesn't turn into a pull.
    private var canPull = false
    private var hasPulled = false

    /// How far the wall is pulled down.
    var distance: CGFloat { Self.farthest * fingers / (fingers + Self.farthest) }
    /// From 0 to 1, when letting go shuffles.
    var progress: Double { min(1, distance / Self.threshold) }

    /// Down just far enough for the eye, with no fingers on it.
    static let held: Pull = {
        var pull = Pull()
        pull.fingers = farthest * threshold / (farthest - threshold)
        return pull
    }()

    mutating func take(_ step: Step, isAtTop: Bool) -> Answer {
        switch step {
        case .began:
            self = Pull()
            canPull = isAtTop
            return Answer()
        case .moved(let down, let across):
            guard canPull else { return Answer() }
            if fingers == 0 {
                guard down != 0 || across != 0 else { return Answer() }
                // Scrolling into the wall, or sideways, is the scroll view's own.
                guard down > 0, down >= abs(across) else {
                    canPull = hasPulled
                    return Answer()
                }
            }
            fingers = max(0, fingers + down)
            hasPulled = true
            return Answer(isTaken: true)
        case .ended, .cancelled:
            let shuffles = step == .ended && progress >= 1
            (fingers, canPull) = (0, false)
            return Answer(shuffles: shuffles)
        case .momentum:
            return Answer(isTaken: hasPulled)
        }
    }
}

/// Kept apart from the wall, so pulling moves it without drawing it again.
@MainActor @Observable final class PullState {
    /// The eye is seen for at least this many seconds before the wall shuffles, however quick the pull.
    static let shortest = 2.0

    fileprivate(set) var pull = Pull()
    /// When this pull first went far enough. The eye looks around from then on.
    private(set) var reached: Date?
    @ObservationIgnored var isAtTop = true
    /// True from letting go until the wall shuffles.
    @ObservationIgnored private(set) var isWaiting = false
    /// Fingers that were down during the wait are ignored until they're lifted.
    @ObservationIgnored private var ignoresFingers = false
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let wait: (Double) async -> Void

    init(now: @escaping () -> Date = { .now }, wait: @escaping (Double) async -> Void = { try? await Task.sleep(for: .seconds($0)) }) {
        (self.now, self.wait) = (now, wait)
    }

    /// True when the scroll view shouldn't get this step.
    func take(_ step: Pull.Step, reduceMotion: Bool, shuffle: @escaping () -> Void) -> Bool {
        if step == .began { ignoresFingers = isWaiting }
        if isWaiting || ignoresFingers { return true }
        var next = pull
        let answer = next.take(step, isAtTop: isAtTop)
        if step == .began { reached = nil } else if reached == nil, next.progress >= 1 { reached = now() }
        let left = answer.shuffles ? Self.shortest - now().timeIntervalSince(reached ?? now()) : 0
        if left > 0 {
            (isWaiting, ignoresFingers) = (true, true)
            next = .held
        }
        if next.distance < pull.distance, step == .ended || step == .cancelled {
            withAnimation(Movement.wallLetGo(reduceMotion: reduceMotion)) { pull = next }
        } else if next != pull {
            pull = next
        }
        if left > 0 {
            Task {
                await wait(left)
                isWaiting = false
                withAnimation(Movement.wallLetGo(reduceMotion: reduceMotion)) { pull = Pull() }
                shuffle()
            }
        } else if answer.shuffles {
            shuffle()
        }
        return answer.isTaken
    }
}

/// Moves the wall down with the fingers.
struct Pulled: ViewModifier {
    let state: PullState
    func body(content: Content) -> some View { content.offset(y: state.pull.distance) }
}

/// Fills up in the space that opens above the tiles, then opens into the magpie's eye. It keeps looking around until
/// the wall shuffles.
struct PullEye: View {
    let state: PullState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let distance = state.pull.distance
        // Stands still once the wall is let go, and closes as it goes back up.
        TimelineView(.animation(paused: reduceMotion || distance == 0 || state.reached == nil)) { time in
            Eye(distance: distance, gaze: state.reached.map { Gaze(at: time.date.timeIntervalSince($0)) } ?? Gaze(), staysRing: reduceMotion)
        }
        .frame(maxWidth: .infinity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Where the eye looks, and whether it blinks, some seconds after it opened. It goes round every three seconds.
    struct Gaze: Equatable {
        /// In the drawing's own units, from the middle.
        var x = 0.0, y = 0.0
        /// From 0 to 1, when it's shut.
        var shut = 0.0

        init() {}

        init(at seconds: Double) {
            let time = max(0, seconds).truncatingRemainder(dividingBy: 3)
            /// From 0 to 1 just after a moment.
            func after(_ moment: Double) -> Double {
                let part = min(max((time - moment) / 0.18, 0), 1)
                return part * part * (3 - 2 * part)
            }
            // Left, right, down at the wall, and back to the middle.
            x = -6 * after(0.6) + 12 * after(1.2) - 6 * after(1.9)
            y = 6 * after(1.9) - 6 * after(2.6)
            shut = [0.5, 1.8, 2.78].map { max(0, 1 - abs(time - $0 - 0.08) / 0.08) }.max() ?? 0
        }
    }

    /// Drawn again for every step on the way back up.
    private struct Eye: View, Animatable {
        nonisolated var distance: CGFloat
        let gaze: Gaze
        let staysRing: Bool
        nonisolated var animatableData: CGFloat {
            get { distance }
            set { distance = newValue }
        }

        var body: some View {
            let progress = min(1, distance / Pull.threshold)
            let open = staysRing ? 0 : min(max((progress - 0.4) / 0.6, 0), 1)
            let filled = staysRing ? progress : min(1, progress / 0.4)
            Canvas { context, size in
                context.translateBy(x: size.width / 2, y: size.height / 2)
                context.scaleBy(x: Theme.Size.pullEye, y: Theme.Size.pullEye * max(0.08, 1 - gaze.shut * open))
                let ring = Path { $0.addArc(center: .zero, radius: 13 + 6 * open, startAngle: .degrees(-90), endAngle: .degrees(360 * Double(filled) - 90), clockwise: false) }
                context.stroke(ring, with: .color(Theme.Colors.ink), lineWidth: 10 - 4 * open)
                let pupil = CGRect(x: gaze.x * open, y: gaze.y * open, width: 0, height: 0).insetBy(dx: -8 * open, dy: -8 * open)
                context.fill(Path(ellipseIn: pupil), with: .color(Theme.Colors.ink))
            }
            .frame(height: distance + Theme.Size.wallGap)
            .opacity(progress)
        }
    }
}

/// Hears two-finger scrolls over the wall before the scroll view does, only inside Magpie's own window.
struct PullListener: NSViewRepresentable {
    let isOn: Bool
    /// Returns true to keep the step from the scroll view.
    let step: (Pull.Step) -> Bool

    func makeNSView(context: Context) -> Listener { Listener() }
    func updateNSView(_ view: Listener, context: Context) { (view.isOn, view.step) = (isOn, step) }

    final class Listener: NSView {
        var isOn = false
        var step: (Pull.Step) -> Bool = { _ in false }
        private var monitor: Any?

        // Listens only while its page is in a window.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, self.isOn, let window = self.window, event.window === window, window.attachedSheet == nil,
                      let step = Self.step(phase: event.phase, momentum: event.momentumPhase, down: event.scrollingDeltaY, across: event.scrollingDeltaX),
                      // A scroll that started over the wall is followed to its end.
                      step != .began || self.bounds.contains(self.convert(event.locationInWindow, from: nil)) else { return event }
                return self.step(step) ? nil : event
            }
        }

        /// Nil for an ordinary mouse wheel, which has no fingers to follow.
        static func step(phase: NSEvent.Phase, momentum: NSEvent.Phase, down: CGFloat, across: CGFloat) -> Pull.Step? {
            if !momentum.isEmpty { return .momentum }
            if phase.contains(.began) { return .began }
            if phase.contains(.ended) { return .ended }
            if phase.contains(.cancelled) { return .cancelled }
            return phase.contains(.changed) ? .moved(down, across: across) : nil
        }
    }
}

extension FocusedValues {
    /// Set while Explore is in front.
    @Entry var shuffleExplore: (() -> Void)?
}

/// For a mouse that can't pull past the top, and for VoiceOver.
struct ShuffleCommand: Commands {
    @FocusedValue(\.shuffleExplore) private var shuffle

    var body: some Commands {
        CommandGroup(before: .toolbar) {
            Button("Shuffle Explore") { shuffle?() }
                .keyboardShortcut("r")
                .disabled(shuffle == nil)
            Divider()
        }
    }
}
