import AppKit
import Testing
@testable import Magpie

@MainActor @Suite struct PhotoKeysTests {
    @Test func stepsAndStartsOver() {
        let photos = ["a", "b", "c"]
        #expect(PhotoKeys.next(after: "a", in: photos, forward: true) == "b")
        #expect(PhotoKeys.next(after: "c", in: photos, forward: true) == "a")
        #expect(PhotoKeys.next(after: "a", in: photos, forward: false) == "c")
        #expect(PhotoKeys.next(after: "a", in: ["a"], forward: true) == nil && PhotoKeys.next(after: nil, in: [], forward: true) == nil)
    }

    @Test func leavesOtherKeysAndTypingAlone() throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: .titled, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        func press(_ code: UInt16, _ flags: NSEvent.ModifierFlags = [.numericPad, .function]) throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber,
                                          context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code))
        }
        #expect(try PhotoKeys.direction(press(124), in: window) == true && PhotoKeys.direction(press(123), in: window) == false)
        #expect(try PhotoKeys.direction(press(125), in: window) == nil && PhotoKeys.direction(press(124, .command), in: window) == nil)
        #expect(try PhotoKeys.direction(press(124), in: nil) == nil)
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 100, height: 20))
        window.contentView?.addSubview(field)
        #expect(window.makeFirstResponder(field) && window.firstResponder is NSText)
        #expect(try PhotoKeys.direction(press(124), in: window) == nil)
        window.makeFirstResponder(nil)
        #expect(try PhotoKeys.direction(press(124), in: window) == true)
    }
}
