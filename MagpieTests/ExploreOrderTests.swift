import Foundation
import SwiftUI
import Testing
@testable import Magpie

@Suite struct ExploreOrderTests {
    private func order(_ items: [Int], _ seed: UInt64?) -> [Int] { ExploreOrder.sorted(items, seed: seed) { $0 } }

    @Test func theOrderFollowsTheSeed() {
        let items = Array(-5..<100)
        #expect(order(items, nil) == items)
        #expect(order(items, 7) != items && order(items, 7).sorted() == items)
        #expect(order(items, 7) == order(items.reversed(), 7))
        #expect(order(items, 7) != order(items, 8))
        // Written down, so a change to the hash that would move the user's wall is noticed.
        #expect(order(Array(0..<8), 42) == [5, 2, 7, 3, 4, 0, 1, 6])
    }

    @Test(arguments: [1, 42, .max] as [UInt64]) func addingOrDeletingAnItemMovesNoOther(seed: UInt64) {
        let items = Array(0..<100)
        let all = order(items, seed)
        #expect(order(items.filter { $0 != 31 }, seed) == all.filter { $0 != 31 })
        #expect(order([-1] + items, seed).filter { $0 != -1 } == all)
    }

    @Test func theSeedIsKeptUntilTheNextShuffle() throws {
        let name = "ExploreOrderTests-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(ExploreOrder.seed(in: defaults) == nil)
        let first = ExploreOrder.shuffle(in: defaults)
        let later = try #require(UserDefaults(suiteName: name))
        #expect(ExploreOrder.seed(in: later) == first)
        #expect(ExploreOrder.shuffle(in: defaults) != first)
    }

    // MARK: The pull

    /// Goes through the steps and counts how often the wall would shuffle.
    private func shuffles(_ steps: [Pull.Step], isAtTop: Bool = true) -> Int {
        var pull = Pull()
        return steps.count { pull.take($0, isAtTop: isAtTop).shuffles }
    }

    private let drag = Array(repeating: Pull.Step.moved(10), count: 10)

    @Test func aPullShufflesOnceWhenItIsLetGo() {
        #expect(shuffles([.began] + drag + [.ended]) == 1)
        #expect(shuffles([.began] + drag + [.ended, .momentum, .momentum]) == 1)
        #expect(shuffles([.began] + drag + [.ended] + [.began] + drag + [.ended]) == 2)
        #expect(shuffles([.began] + drag) == 0)
    }

    @Test func nothingElseShuffles() {
        // Too short, pushed back before letting go, or stopped by macOS.
        #expect(shuffles([.began] + drag.prefix(5) + [.ended]) == 0)
        #expect(shuffles([.began] + drag + [.moved(-70), .ended]) == 0)
        #expect(shuffles([.began] + drag + [.cancelled]) == 0)
        // A swipe up from further down, however fast, and what follows it.
        #expect(shuffles([.began, .moved(900), .moved(900), .ended, .momentum, .momentum], isAtTop: false) == 0)
        // Sideways, and down into the wall and back.
        #expect(shuffles([.began, .moved(5, across: 40), .moved(200), .ended]) == 0)
        #expect(shuffles([.began, .moved(-40), .moved(300), .ended]) == 0)
    }

    @Test func theWallFollowsTheFingers() {
        var pull = Pull()
        #expect(!pull.take(.began, isAtTop: true).isTaken)
        #expect(pull.take(.moved(30), isAtTop: true).isTaken && pull.distance > 20 && pull.progress < 1)
        let before = pull.distance
        #expect(pull.take(.moved(100), isAtTop: true).isTaken && pull.distance > before && pull.distance < 110 && pull.progress == 1)
        // Pushed all the way back, the wall doesn't scroll away under the same fingers.
        #expect(pull.take(.moved(-500), isAtTop: true).isTaken && pull.distance == 0)
        _ = pull.take(.ended, isAtTop: true)
        #expect(pull.distance == 0 && pull.take(.momentum, isAtTop: true).isTaken)
        // Ordinary scrolling is left alone.
        _ = pull.take(.began, isAtTop: true)
        #expect(!pull.take(.moved(-10), isAtTop: true).isTaken && !pull.take(.momentum, isAtTop: true).isTaken && pull.distance == 0)
    }

    @MainActor @Test func trackpadStepsAreToldApart() {
        typealias Listener = PullListener.Listener
        #expect(Listener.step(phase: .began, momentum: [], down: 1, across: 0) == .began)
        #expect(Listener.step(phase: .changed, momentum: [], down: 8, across: 2) == .moved(8, across: 2))
        #expect(Listener.step(phase: .ended, momentum: [], down: 0, across: 0) == .ended)
        #expect(Listener.step(phase: [], momentum: .changed, down: 8, across: 0) == .momentum)
        // A mouse wheel, and fingers resting on the trackpad.
        #expect(Listener.step(phase: [], momentum: [], down: 8, across: 0) == nil && Listener.step(phase: .mayBegin, momentum: [], down: 0, across: 0) == nil)
    }

    /// The eye looks left, right, down and ahead again, blinking, for as long as the wall is held.
    @Test func theEyeKeepsLookingAround() {
        typealias Gaze = PullEye.Gaze
        #expect(Gaze(at: 0) == Gaze() && Gaze(at: -1) == Gaze())
        #expect([1.0, 1.6, 2.3, 2.95].map { Gaze(at: $0).x.rounded() } == [-6, 6, 0, 0])
        #expect([1.0, 1.6, 2.3, 2.95].map { Gaze(at: $0).y.rounded() } == [0, 0, 6, 0])
        #expect(Gaze(at: 0.58).shut > 0.95 && Gaze(at: 1).shut == 0)
        // The same after a minute of holding, and no jump where it starts again.
        #expect(abs(Gaze(at: 61).x - Gaze(at: 1).x) < 0.001)
        #expect(abs(Gaze(at: 2.999).x) + abs(Gaze(at: 2.999).y) + Gaze(at: 2.999).shut < 0.01)
    }

    @MainActor @Test func theEyeStartsOncePulledFarEnough() {
        let state = PullState(wait: { _ in })
        func take(_ step: Pull.Step) { _ = state.take(step, reduceMotion: true) {} }
        take(.began)
        take(.moved(40))
        #expect(state.reached == nil)
        take(.moved(200))
        let reached = state.reached
        #expect(reached != nil)
        take(.moved(1))
        #expect(state.reached == reached)
        take(.cancelled)
        take(.began)
        #expect(state.reached == nil)
    }

    /// A clock that only moves when it's told to, and a wait that ends when it's told to.
    @MainActor private final class Clock {
        var now = Date(timeIntervalSinceReferenceDate: 0)
        var waited: [Double] = []
        var end: CheckedContinuation<Void, Never>?
        func wait(_ seconds: Double) async {
            waited.append(seconds)
            await withCheckedContinuation { end = $0 }
        }
    }

    @MainActor @Test(arguments: [false, true]) func aQuickPullShowsTheEyeForTwoSeconds(reduceMotion: Bool) async {
        let clock = Clock()
        let state = PullState(now: { clock.now }, wait: { await clock.wait($0) })
        var shuffles = 0
        func take(_ step: Pull.Step) -> Bool { state.take(step, reduceMotion: reduceMotion) { shuffles += 1 } }
        _ = take(.began)
        _ = take(.moved(300))
        clock.now += 0.25
        _ = take(.ended)
        while clock.end == nil { await Task.yield() }
        // Still down, with the eye open, and nothing new yet.
        #expect(clock.waited == [1.75] && shuffles == 0 && state.isWaiting && state.reached != nil)
        #expect(abs(state.pull.distance - Pull.threshold) < 0.01)
        // More pulls and scrolls do nothing, also when the fingers are still down as the wait ends.
        #expect(take(.momentum) && take(.began) && take(.moved(300)) && take(.ended) && take(.began) && take(.moved(300)))
        #expect(abs(state.pull.distance - Pull.threshold) < 0.01)
        clock.end?.resume()
        while state.isWaiting { await Task.yield() }
        #expect(shuffles == 1 && state.pull.distance == 0 && clock.waited.count == 1)
        #expect(take(.moved(300)) && take(.ended) && take(.momentum) && shuffles == 1 && state.pull.distance == 0)
        // The next one works as ever.
        #expect(!take(.began) && take(.moved(40)) && state.pull.distance > 0)
    }

    @MainActor @Test func aLongPullShufflesAtOnce() {
        let clock = Clock()
        let state = PullState(now: { clock.now }, wait: { await clock.wait($0) })
        var shuffles = 0
        func take(_ step: Pull.Step) { _ = state.take(step, reduceMotion: false) { shuffles += 1 } }
        take(.began)
        take(.moved(300))
        clock.now += 2
        take(.ended)
        #expect(shuffles == 1 && !state.isWaiting && clock.waited.isEmpty && state.pull.distance == 0)
        // Too short to count, so there's no wait either.
        take(.began)
        take(.moved(20))
        take(.ended)
        #expect(shuffles == 1 && !state.isWaiting && clock.waited.isEmpty)
    }

    @Test func theMagpieBlinksNowAndThen() {
        var random = SystemRandomNumberGenerator()
        let blinks = (0..<500).map { _ in Blink.next(using: &random) }
        #expect(blinks.allSatisfy { (3...7).contains($0.wait) && (1...2).contains($0.times) })
        #expect(Set(blinks.map(\.wait)).count > 400 && Set(blinks.map(\.times)) == [1, 2])
        #expect(blinks.count { $0.times == 2 } < 250)
    }
}
