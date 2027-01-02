import AppKit
import SwiftData
import SwiftUI
import Testing
@testable import Magpie

@MainActor @Suite(.serialized) struct SwipeBackTests {
    /// Goes through the steps, 10 milliseconds apart, and gives what each one changed.
    private func changes(_ steps: [Pull.Step], follows: Bool = true, canStart: Bool = true) -> [SwipeBack.Change] {
        var swipe = SwipeBack()
        return steps.enumerated().compactMap { index, step in
            swipe.take(step, at: Double(index) / 100, start: canStart && step == .began ? .init(follows: follows, width: 1000) : nil).change
        }
    }

    private func across(_ distance: CGFloat, times: Int) -> [Pull.Step] { Array(repeating: .moved(0, across: distance), count: times) }

    private func goesBack(_ steps: [Pull.Step]) -> Bool {
        if case .finished = changes(steps).last { true } else { false }
    }

    // MARK: Following the fingers

    @Test func thePageFollowsTheFingersBothWays() {
        #expect(changes([.began, .moved(1, across: 15), .moved(0, across: 100), .moved(30, across: -40)]) == [.moved(5), .moved(105), .moved(65)])
        // Never past its place, or out of the window.
        #expect(changes([.began] + across(20, times: 1) + across(-300, times: 1) + across(50, times: 1)) == [.moved(10), .moved(0), .moved(50)])
        #expect(changes([.began] + across(20, times: 1) + across(3000, times: 1)) == [.moved(10), .moved(1000)])
    }

    @Test func lettingGoSlowlyGoesByTheDistance() {
        #expect(goesBack([.began] + across(3, times: 200) + [.ended]))
        #expect(!goesBack([.began] + across(3, times: 150) + [.ended]))
        // Far enough, but macOS stopped it.
        #expect(changes([.began] + across(3, times: 200) + [.cancelled]).last == .cancelled(speed: 0))
    }

    @Test func aFlickDecidesByItself() {
        #expect(goesBack([.began] + across(20, times: 4) + [.ended]))
        // Back the other way, from almost all the way out.
        #expect(!goesBack([.began] + across(30, times: 30) + across(-20, times: 8) + [.ended]))
        // Fingers that stop before they're lifted.
        #expect(!goesBack([.began] + across(20, times: 4) + across(0, times: 12) + [.ended]))
        #expect(SwipeBack.goesBack(from: 501, width: 1000, speed: -499) && !SwipeBack.goesBack(from: 499, width: 1000, speed: 499))
    }

    @Test func nothingElseMovesThePage() {
        #expect(changes([.began] + across(30, times: 9) + [.ended], canStart: false).isEmpty)
        // Fingers that were down before the page opened.
        #expect(changes(across(30, times: 9) + [.ended]).isEmpty)
        // Too short, also with what follows it.
        #expect(changes([.began, .moved(0, across: 8), .ended, .momentum, .moved(0, across: 90)]).isEmpty)
        // Up, down, at a slant, and the other way, also when it turns sideways later.
        #expect(changes([.began, .moved(-200), .ended]).isEmpty)
        #expect(changes([.began, .moved(20, across: 5)] + across(30, times: 9)).isEmpty)
        #expect(changes([.began, .moved(40, across: 45)] + across(30, times: 9)).isEmpty)
        #expect(changes([.began, .moved(0, across: -60)] + across(30, times: 9)).isEmpty)
    }

    @Test(arguments: [true, false]) func theRestOfTheSwipeScrollsNothing(follows: Bool) {
        var swipe = SwipeBack()
        #expect(!swipe.take(.began, at: 0, start: .init(follows: follows, width: 1000)).isTaken)
        #expect(swipe.take(.moved(0, across: 60), at: 0.01).isTaken)
        if follows { #expect(swipe.take(.ended, at: 0.02).change == .finished(speed: 750)) }
        for step in [Pull.Step.moved(30, across: 5), .ended, .momentum] { #expect(swipe.take(step, at: 0.03) == .init(isTaken: true)) }
        #expect(!swipe.take(.began, at: 1).isTaken && !swipe.take(.moved(-30), at: 1.01).isTaken)
    }

    /// With Reduce Motion on.
    @Test func withoutFollowingItGoesBackOnceAndAtOnce() {
        #expect(changes([.began] + across(15, times: 8) + [.ended, .momentum], follows: false) == [.wentBack])
        #expect(changes([.began, .moved(0, across: 30), .ended, .moved(0, across: 90)], follows: false).isEmpty)
    }

    // MARK: In the window

    /// A window nobody sees. It's left up: putting away the last window quits the app, and the tests still to come with it.
    private func window(_ view: some View) -> NSWindow {
        let window = NSPanel(contentRect: NSRect(x: -6000, y: -6000, width: 1280, height: 700), styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.orderBack(nil)
        return window
    }

    private func listener(_ view: NSView) -> SwipeBackListener.Listener? { view as? SwipeBackListener.Listener ?? view.subviews.lazy.compactMap(listener).first }

    private func swipe(_ listener: SwipeBackListener.Listener, _ steps: [Pull.Step]) {
        for (index, step) in ([.began] + steps).enumerated() { _ = listener.take(step, at: NSPoint(x: 600, y: 400), time: Double(index) / 100) }
    }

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
        let window = window(MainWindow(startsOn: .saved, startsInside: items).modelContainer(container))
        try await wait { window.contentView.flatMap(listener)?.isOn == true }
        let found = try #require(window.contentView.flatMap(listener))
        try #require(found.isOn)

        func press(_ key: String, _ code: UInt16) throws {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber,
                                                      context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code))
            #expect(window.performKeyEquivalent(with: event))
        }
        if NSEvent.isSwipeTrackingFromScrollEventsEnabled {
            swipe(found, [.moved(0, across: 100), .ended])
            // Another one before the page is gone does nothing.
            swipe(found, [.moved(0, across: 100), .ended])
            try await wait { found.slide?.isActive == false }
            try await Task.sleep(for: .milliseconds(100))
            // One item is still open.
            #expect(found.isOn && found.slide?.offset == 0)

            // A form that opens in the middle of a swipe puts the page back.
            swipe(found, [.moved(0, across: 100)])
            try await Task.sleep(for: .milliseconds(100))
            try press("e", 14)
            try await wait { !found.isOn }
            #expect(!found.isOn)
            try await wait { found.slide?.isActive == false }
            swipe(found, [.moved(0, across: 100), .ended])
            #expect(!found.isOn && found.slide?.isActive == false && found.slide?.offset == 0)
        }
    }

    @Test func goesBackToThePageUnderTheItem() async throws {
        let container = try collectionForScreen()
        let item = Item(position: 0, name: "Only", category: "Home")
        container.mainContext.insert(item)
        let window = window(MainWindow(startsOn: .saved, startsInside: [item]).modelContainer(container))
        try await wait { window.contentView.flatMap(listener)?.isOn == true }
        let found = try #require(window.contentView.flatMap(listener))
        guard NSEvent.isSwipeTrackingFromScrollEventsEnabled else { return }
        // Stopped before the end, the page goes back into place.
        swipe(found, [.moved(0, across: 100), .cancelled])
        #expect(found.slide?.isActive == true)
        try await wait { found.slide?.isActive == false }
        try await Task.sleep(for: .milliseconds(100))
        #expect(found.isOn && found.slide?.offset == 0)
        swipe(found, [.moved(0, across: 100), .ended])
        try await wait { !found.isOn }
        #expect(!found.isOn && found.slide?.isActive == false && found.slide?.offset == 0)
    }

    /// It would change color during a swipe otherwise.
    @Test func theLineUnderTheHeaderIsTheSameEverywhere() async throws {
        let container = try collectionForScreen()
        let item = Item(position: 0, name: "Only", category: "Home")
        container.mainContext.insert(item)
        func line(_ screen: MainWindow.Screen, _ open: [Item] = []) async throws -> [CGFloat] {
            let view = try #require(window(MainWindow(startsOn: screen, startsInside: open).modelContainer(container)).contentView)
            try await wait { view.subviews.count > 1 }
            try await Task.sleep(for: .milliseconds(300))
            let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let color = try #require(bitmap.colorAt(x: 10, y: 0)?.usingColorSpace(.sRGB))
            return [color.redComponent, color.greenComponent, color.blueComponent]
        }
        let light = try await line(.explore)
        #expect(light[0] > 0.8 && light[0] < 0.95)
        #expect(try await line(.saved) == light)
        #expect(try await line(.collection) == light)
        #expect(try await line(.saved, [item]) == light)
    }
}
