import AppKit
import SwiftUI

/// Two fingers swiped sideways on an item's page, for going back. The page follows the fingers.
struct SwipeBack {
    enum Change: Equatable {
        /// How far the page is to the right of its place.
        case moved(CGFloat)
        /// Let go, or stopped by macOS. The speed is in points a second, to the right.
        case finished(speed: CGFloat), cancelled(speed: CGFloat)
        /// At once, for when the page doesn't follow.
        case wentBack
    }

    struct Answer: Equatable {
        /// True when nothing else should get this step.
        var isTaken = false
        var change: Change?
    }

    /// How the fingers came down.
    struct Start {
        /// Follows the fingers. Without it, the page goes back at once after `threshold`.
        var follows = true
        /// The width of the page.
        var width: CGFloat
    }

    /// How far the fingers have to go when the page doesn't follow them.
    static let threshold: CGFloat = 50
    /// A flick at least this fast decides by itself, in either direction. In points a second.
    static let flick: CGFloat = 500
    /// Less than this could still turn into a scroll up or down.
    private static let slack: CGFloat = 10
    /// The speed on letting go comes from this many seconds before it, so fingers that stop first have none.
    private static let recent = 0.08

    private enum State { case off, deciding, following, done }
    private var state = State.off
    private var page = Start(width: 0)
    private var across: CGFloat = 0
    private var down: CGFloat = 0
    private var offset: CGFloat = 0
    private var moves: [(time: TimeInterval, across: CGFloat)] = []

    /// Whether letting go here goes back.
    static func goesBack(from offset: CGFloat, width: CGFloat, speed: CGFloat) -> Bool {
        abs(speed) >= flick ? speed > 0 : offset > width / 2
    }

    /// `start` is for the fingers coming down, and nil where a swipe can't start. `time` is in seconds.
    mutating func take(_ step: Pull.Step, at time: TimeInterval, start: Start? = nil) -> Answer {
        switch step {
        case .began:
            self = SwipeBack()
            if let start { (state, page) = (.deciding, start) }
        case .moved(let down, let across) where state == .deciding:
            self.down += down
            self.across += across
            moves.append((time, across))
            let isSideways = abs(self.down) <= self.across / 2
            if self.across < -Self.slack || (abs(self.down) > Self.slack && !isSideways) {
                state = .off
            } else if !page.follows {
                guard self.across >= Self.threshold else { break }
                state = .done
                return Answer(isTaken: true, change: .wentBack)
            } else if self.across >= Self.slack, isSideways {
                state = .following
                // From here, so the page doesn't jump.
                offset = min(self.across - Self.slack, page.width)
                return Answer(isTaken: true, change: .moved(offset))
            }
        case .moved(_, let across) where state == .following:
            offset = min(max(0, offset + across), page.width)
            moves.append((time, across))
            moves.removeAll { $0.time < time - Self.recent }
            return Answer(isTaken: true, change: .moved(offset))
        case .ended where state == .following:
            state = .done
            let speed = moves.filter { $0.time >= time - Self.recent }.map(\.across).reduce(0, +) / Self.recent
            return Answer(isTaken: true, change: Self.goesBack(from: offset, width: page.width, speed: speed) ? .finished(speed: speed) : .cancelled(speed: speed))
        case .cancelled where state == .following:
            state = .done
            return Answer(isTaken: true, change: .cancelled(speed: 0))
        case .ended, .cancelled:
            if state == .deciding { state = .off }
        case .moved, .momentum:
            break
        }
        // The rest of the swipe would otherwise scroll the page that's now under the fingers.
        return Answer(isTaken: state == .done)
    }
}

/// Where the page is during a swipe. Only `Slid` reads the offset, so a swipe moves the page without laying anything out again.
@MainActor @Observable final class Slide {
    /// True from the first movement until the page is back in place or gone. The page under it shows meanwhile.
    private(set) var isActive = false
    fileprivate(set) var offset: CGFloat = 0
    /// True while the page moves by itself. A new swipe waits for it.
    @ObservationIgnored private(set) var isSettling = false
    /// Goes up when the slide is over, so an animation from before it changes nothing.
    @ObservationIgnored private var round = 0

    func take(_ change: SwipeBack.Change, width: CGFloat, goBack: @escaping () -> Void) {
        switch change {
        case .moved(let offset):
            if !isActive { isActive = true }
            self.offset = offset
        case .finished(let speed):
            // A little past the edge, so the end of the animation, which is slow, isn't seen.
            settle(at: width * 1.03, speed: speed, then: goBack)
        case .cancelled(let speed):
            settle(at: 0, speed: -speed) {}
        case .wentBack:
            goBack()
        }
    }

    /// Puts the page back in its place at once, for when something else changed what's open.
    func reset() {
        round += 1
        isSettling = false
        if offset != 0 { offset = 0 }
        if isActive { isActive = false }
    }

    /// `speed` is towards `end`.
    private func settle(at end: CGFloat, speed: CGFloat, then finish: @escaping () -> Void) {
        guard isActive else { return }
        isSettling = true
        let (distance, round) = (abs(end - offset), round)
        withAnimation(Movement.pageLetGo(speed: speed, distance: distance), completionCriteria: .logicallyComplete) { offset = end } completion: { [weak self] in
            guard let self, self.round == round else { return }
            self.reset()
            finish()
        }
    }
}

/// An item's page on paper, moved to the right by a swipe. At rest, its edge line is just outside the window.
struct Slid: ViewModifier {
    let slide: Slide
    /// False for the page under the one that moves.
    let isOnTop: Bool

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.Colors.paper)
            .overlay(alignment: .leading) { Theme.Colors.line.frame(width: Theme.Size.line).offset(x: -Theme.Size.line) }
            .offset(x: isOnTop ? slide.offset : 0)
    }
}

/// Hears two-finger swipes over an item's page. It stays in the window after going back, to follow the swipe to its end.
struct SwipeBackListener: NSViewRepresentable {
    let isOn: Bool
    let slide: Slide
    let goBack: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> Listener { Listener() }
    func updateNSView(_ view: Listener, context: Context) { (view.isOn, view.slide, view.goBack, view.follows) = (isOn, slide, goBack, !reduceMotion) }

    final class Listener: NSView {
        var isOn = false
        var follows = true
        var slide: Slide?
        var goBack: () -> Void = {}
        private var swipe = SwipeBack()
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, let window = self.window, event.window === window,
                      let step = PullListener.Listener.step(phase: event.phase, momentum: event.momentumPhase, down: event.scrollingDeltaY, across: event.scrollingDeltaX)
                else { return event }
                return self.take(step, at: event.locationInWindow, time: event.timestamp) ? nil : event
            }
        }

        /// True when nothing else should get this step.
        func take(_ step: Pull.Step, at point: NSPoint, time: TimeInterval) -> Bool {
            // The end of the last swipe never came.
            if step == .began, let slide, slide.isActive, !slide.isSettling { slide.reset() }
            let canStart = step == .began && slide?.isSettling == false && canStart(at: point)
            let answer = swipe.take(step, at: time, start: canStart ? .init(follows: follows, width: bounds.width) : nil)
            // Something else may have closed the page, or opened a form, since the fingers came down.
            if let change = answer.change, isOn { slide?.take(change, width: bounds.width, goBack: goBack) }
            return answer.isTaken
        }

        /// Follows "Swipe between pages" in the Mac's Trackpad settings.
        private func canStart(at point: NSPoint) -> Bool {
            guard isOn, NSEvent.isSwipeTrackingFromScrollEventsEnabled, let window, window.attachedSheet == nil,
                  bounds.contains(convert(point, from: nil)) else { return false }
            return !Self.scrollsSideways(at: point, in: window)
        }

        /// True over a row of photos that's too long to show at once. There, the swipe scrolls the row.
        static func scrollsSideways(at point: NSPoint, in window: NSWindow) -> Bool {
            guard let content = window.contentView else { return false }
            func look(in view: NSView) -> Bool {
                guard !view.isHidden, view.convert(view.bounds, to: nil).contains(point) else { return false }
                if let scroll = view as? NSScrollView, let document = scroll.documentView,
                   document.frame.width > scroll.contentView.bounds.width + 1 { return true }
                return view.subviews.contains(where: look)
            }
            return look(in: content)
        }
    }
}
