import AppKit
import SwiftUI

/// Two fingers swiped sideways on an item's page, for going back.
struct SwipeBack {
    /// How far the fingers have to go.
    static let threshold: CGFloat = 50
    /// Less than this could still turn into a scroll up or down.
    private static let slack: CGFloat = 10

    private enum State { case off, following, done }
    private var state = State.off
    private var across: CGFloat = 0
    private var down: CGFloat = 0

    struct Answer: Equatable {
        /// True when nothing else should get this step.
        var isTaken = false
        var goesBack = false
    }

    /// `canStart` only counts as the fingers come down.
    mutating func take(_ step: Pull.Step, canStart: Bool) -> Answer {
        switch step {
        case .began:
            self = SwipeBack()
            if canStart { state = .following }
        case .moved(let down, let across):
            guard state == .following else { break }
            self.down += down
            self.across += across
            if self.across < -Self.slack || abs(self.down) > max(Self.slack, self.across / 2) {
                state = .off
            } else if self.across >= Self.threshold {
                state = .done
                return Answer(isTaken: true, goesBack: true)
            }
        case .ended, .cancelled:
            if state == .following { state = .off }
        case .momentum:
            break
        }
        // The rest of the swipe would otherwise scroll the page that's now under the fingers.
        return Answer(isTaken: state == .done)
    }
}

/// Hears two-finger swipes over an item's page. It stays in the window after going back, to follow the swipe to its end.
struct SwipeBackListener: NSViewRepresentable {
    let isOn: Bool
    let goBack: () -> Void

    func makeNSView(context: Context) -> Listener { Listener() }
    func updateNSView(_ view: Listener, context: Context) { (view.isOn, view.goBack) = (isOn, goBack) }

    final class Listener: NSView {
        var isOn = false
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
                return self.take(step, at: event.locationInWindow) ? nil : event
            }
        }

        /// True when nothing else should get this step.
        func take(_ step: Pull.Step, at point: NSPoint) -> Bool {
            let answer = swipe.take(step, canStart: step == .began && canStart(at: point))
            if answer.goesBack, isOn { goBack() }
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
