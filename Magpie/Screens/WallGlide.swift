import AppKit
import SwiftUI

/// Scrolls the wall up to the top when Explore is clicked again. SwiftUI's own animated scroll always takes a fifth of a
/// second, which looks like a jump from far down. Goes inside the scroll view.
struct WallGlide: NSViewRepresentable {
    /// Goes up each time the wall should go to the top.
    let clicks: Int
    let reduceMotion: Bool

    func makeNSView(context: Context) -> Glider {
        let view = Glider()
        view.clicks = clicks
        return view
    }

    func updateNSView(_ view: Glider, context: Context) {
        guard view.clicks != clicks else { return }
        view.clicks = clicks
        view.start(reduceMotion: reduceMotion)
    }

    /// Where the wall is at this part of the way, both from 0 to 1. Starts gently and eases to a stop.
    static func part(at time: Double) -> Double {
        let time = min(max(time, 0), 1)
        return time * time * (3 - 2 * time)
    }

    /// In seconds. Longer from further down, but never long.
    static func duration(distance: CGFloat) -> Double { min(0.5, 0.3 + distance / 20_000) }

    final class Glider: NSView {
        var clicks = 0
        private var link: CADisplayLink?
        private var monitor: Any?
        private var (from, top, last) = (CGFloat.zero, CGFloat.zero, CGFloat.zero)
        private var began: CFTimeInterval?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func start(reduceMotion: Bool) {
            stop()
            guard let scroll = enclosingScrollView else { return }
            (from, top) = (scroll.contentView.bounds.minY, -scroll.contentInsets.top)
            guard from > top else { return }
            last = from
            guard !reduceMotion else { return move(scroll, to: top) }
            // Fingers on the wall win. What's left of an earlier scroll doesn't.
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, event.window === self.window else { return event }
                if !event.momentumPhase.isEmpty { return nil }
                self.stop()
                return event
            }
            link = displayLink(target: self, selector: #selector(step))
            link?.add(to: .main, forMode: .common)
        }

        @objc private func step(_ link: CADisplayLink) {
            // Something else moved the wall, such as the scroll bar.
            guard let scroll = enclosingScrollView, abs(scroll.contentView.bounds.minY - last) < 1 else { return stop() }
            let began = began ?? link.timestamp
            self.began = began
            let part = WallGlide.part(at: (link.targetTimestamp - began) / WallGlide.duration(distance: from - top))
            move(scroll, to: part < 1 ? from + (top - from) * part : top)
            if part >= 1 { stop() }
        }

        private func move(_ scroll: NSScrollView, to y: CGFloat) {
            scroll.contentView.scroll(to: NSPoint(x: scroll.contentView.bounds.minX, y: y))
            scroll.reflectScrolledClipView(scroll.contentView)
            last = scroll.contentView.bounds.minY
        }

        private func stop() {
            link?.invalidate()
            if let monitor { NSEvent.removeMonitor(monitor) }
            (link, monitor, began) = (nil, nil, nil)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil { stop() }
        }
    }
}
