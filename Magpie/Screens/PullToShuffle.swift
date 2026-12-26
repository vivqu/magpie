import AppKit
import SwiftUI

/// Pulling the wall down past the top. SwiftUI's scroll view on the Mac reports neither how far it's pulled nor when the
/// fingers let go, so this follows the fingers itself.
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
@Observable final class PullState {
    fileprivate(set) var pull = Pull()
    @ObservationIgnored var isAtTop = true

    /// True when the scroll view shouldn't get this step.
    func take(_ step: Pull.Step, reduceMotion: Bool, shuffle: () -> Void) -> Bool {
        var next = pull
        let answer = next.take(step, isAtTop: isAtTop)
        if next.distance < pull.distance, step == .ended || step == .cancelled {
            withAnimation(Movement.wallLetGo(reduceMotion: reduceMotion)) { pull = next }
        } else if next != pull {
            pull = next
        }
        if answer.shuffles { shuffle() }
        return answer.isTaken
    }
}

/// Moves the wall down with the fingers.
struct Pulled: ViewModifier {
    let state: PullState
    func body(content: Content) -> some View { content.offset(y: state.pull.distance) }
}

/// Fills up in the space that opens above the tiles.
struct PullRing: View {
    let state: PullState

    var body: some View {
        let pull = state.pull
        ProgressView(value: pull.progress)
            .progressViewStyle(.circular)
            .controlSize(.small)
            .opacity(pull.progress)
            .frame(maxWidth: .infinity)
            .frame(height: pull.distance + Theme.Size.wallGap)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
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
