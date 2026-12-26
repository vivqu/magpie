import AppKit
import SwiftUI

/// The left and right arrow keys step through an item's photos, starting over at either end.
enum PhotoKeys {
    /// The photo to show next. Nil when there's nothing to step to.
    static func next(after shown: String?, in photos: [String], forward: Bool) -> String? {
        guard photos.count > 1, let index = photos.firstIndex(where: { $0 == shown }) else { return nil }
        return photos[(index + (forward ? 1 : -1) + photos.count) % photos.count]
    }

    /// True for right, false for left, and nil for any key that isn't for the photos.
    @MainActor static func direction(_ event: NSEvent, in window: NSWindow?) -> Bool? {
        guard let window, event.window === window, window.attachedSheet == nil,
              // While typing, a text view is the one listening. Arrow keys are its own.
              !(window.firstResponder is NSText),
              event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]) else { return nil }
        switch event.keyCode {
        case 123: return false
        case 124: return true
        default: return nil
        }
    }
}

extension View {
    /// Works without clicking anything first. `step` gets true for the right arrow, and returns false to leave the key alone.
    func photoKeys(_ step: @escaping (Bool) -> Bool) -> some View { background(KeyListener(step: step)) }
}

private struct KeyListener: NSViewRepresentable {
    let step: (Bool) -> Bool

    func makeNSView(context: Context) -> Listener { Listener() }
    func updateNSView(_ view: Listener, context: Context) { view.step = step }

    final class Listener: NSView {
        var step: (Bool) -> Bool = { _ in false }
        private var monitor: Any?

        // Listens only while its page is in a window.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let isRight = PhotoKeys.direction(event, in: self.window) else { return event }
                return self.step(isRight) ? nil : event
            }
        }
    }
}
