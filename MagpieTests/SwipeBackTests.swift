import AppKit
import SwiftData
import SwiftUI
import Testing
@testable import Magpie

@MainActor @Suite(.serialized) struct SwipeBackTests {
    /// Goes through the steps and counts how often it would go back.
    private func backs(_ steps: [Pull.Step], canStart: Bool = true) -> Int {
        var swipe = SwipeBack()
        return steps.count { swipe.take($0, canStart: canStart).goesBack }
    }

    private let swipe = Array(repeating: Pull.Step.moved(1, across: 15), count: 8)

    @Test func aSwipeGoesBackOnce() {
        #expect(backs([.began] + swipe + [.ended, .momentum, .momentum]) == 1)
        #expect(backs([.began] + swipe + [.ended, .began] + swipe + [.ended]) == 2)
        // One quick flick.
        #expect(backs([.began, .moved(4, across: 80), .ended]) == 1)
    }

    @Test func nothingElseGoesBack() {
        #expect(backs([.began] + swipe + [.ended], canStart: false) == 0)
        // Fingers that were down before the page opened.
        #expect(backs(swipe + [.ended]) == 0)
        // Too short, also with what follows it.
        #expect(backs([.began, .moved(0, across: 30), .ended, .momentum, .moved(0, across: 90)]) == 0)
        // Up, down, at a slant, and the other way, also when it turns sideways later.
        #expect(backs([.began, .moved(-200), .ended]) == 0)
        #expect(backs([.began, .moved(20, across: 5)] + swipe) == 0)
        #expect(backs([.began, .moved(40, across: 45), .moved(0, across: 90)]) == 0)
        #expect(backs([.began, .moved(0, across: -60), .moved(0, across: 200)]) == 0)
    }

    @Test func theRestOfTheSwipeScrollsNothing() {
        var swipe = SwipeBack()
        #expect(!swipe.take(.began, canStart: true).isTaken && !swipe.take(.moved(0, across: 20), canStart: false).isTaken)
        #expect(swipe.take(.moved(0, across: 60), canStart: false) == .init(isTaken: true, goesBack: true))
        for step in [Pull.Step.moved(30, across: 5), .ended, .momentum] { #expect(swipe.take(step, canStart: false) == .init(isTaken: true)) }
        #expect(!swipe.take(.began, canStart: false).isTaken && !swipe.take(.moved(-30), canStart: false).isTaken)
    }

    /// A window nobody sees. It's left up: putting away the last window quits the app, and the tests still to come with it.
    private func window(_ view: some View) -> NSWindow {
        let window = NSPanel(contentRect: NSRect(x: -6000, y: -6000, width: 1280, height: 700), styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.orderBack(nil)
        return window
    }

    private func listener(_ view: NSView) -> SwipeBackListener.Listener? { view as? SwipeBackListener.Listener ?? view.subviews.lazy.compactMap(listener).first }

    private func wait(_ isDone: () -> Bool) async throws {
        for _ in 0..<100 where !isDone() { try await Task.sleep(for: .milliseconds(30)) }
    }

    @Test func aLongRowOfPhotosKeepsItsOwnScroll() async throws {
        func row(_ count: Int) -> some View {
            ScrollView(.horizontal) { HStack { ForEach(0..<count, id: \.self) { _ in Color.gray.frame(width: 80, height: 100) } } }.frame(height: 100)
        }
        let window = window(VStack(spacing: 0) { row(40); row(3); Color.white })
        func scrolls(_ fromTop: CGFloat) -> Bool {
            SwipeBackListener.Listener.scrollsSideways(at: NSPoint(x: 100, y: (window.contentView?.bounds.height ?? 0) - fromTop), in: window)
        }
        try await wait { scrolls(50) }
        #expect(scrolls(50) && !scrolls(150) && !scrolls(400))
    }

    @Test func goesBackThroughTheItemsButNotFromAForm() async throws {
        let container = try collectionForScreen()
        let items = ["First", "Second"].enumerated().map { Item(position: $0, name: $1, category: "Home") }
        items.forEach(container.mainContext.insert)
        let window = window(MainWindow(startsOnAll: true, startsInside: items).modelContainer(container))
        try await wait { window.contentView.flatMap(listener)?.isOn == true }
        let found = try #require(window.contentView.flatMap(listener))
        try #require(found.isOn)

        func swipe() async throws {
            for step in [Pull.Step.began, .moved(0, across: 80), .ended] { _ = found.take(step, at: NSPoint(x: 600, y: 400)) }
            try await Task.sleep(for: .milliseconds(300))
        }
        func press(_ key: String, _ code: UInt16) throws {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber,
                                                      context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code))
            #expect(window.performKeyEquivalent(with: event))
        }
        if NSEvent.isSwipeTrackingFromScrollEventsEnabled {
            try await swipe()
            #expect(found.isOn)
            try press("e", 14)
            try await wait { !found.isOn }
            #expect(!found.isOn)
            try await swipe()
            #expect(!found.isOn)
        }
    }

    @Test func goesBackToThePageUnderTheItem() async throws {
        let container = try collectionForScreen()
        let item = Item(position: 0, name: "Only", category: "Home")
        container.mainContext.insert(item)
        let window = window(MainWindow(startsOnAll: true, startsInside: [item]).modelContainer(container))
        try await wait { window.contentView.flatMap(listener)?.isOn == true }
        let found = try #require(window.contentView.flatMap(listener))
        for step in [Pull.Step.began, .moved(0, across: 80)] { _ = found.take(step, at: NSPoint(x: 600, y: 400)) }
        try await wait { !found.isOn }
        #expect(found.isOn != NSEvent.isSwipeTrackingFromScrollEventsEnabled)
    }
}
