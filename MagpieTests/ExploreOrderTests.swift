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
        // Written down, so a change to the hash that would move Vivian's wall is noticed.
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
    private func shuffles(_ steps: [(ScrollPhase, CGFloat)]) -> Int {
        var pull = Pull()
        return steps.count { phase, distance in
            let fires = pull.change(to: phase)
            pull.move(to: distance)
            return fires
        }
    }

    @Test func aPullShufflesOnceWhenItIsLetGo() {
        #expect(shuffles([(.interacting, 0), (.interacting, 80), (.decelerating, 80), (.decelerating, 30), (.idle, 0)]) == 1)
        #expect(shuffles([(.interacting, 0), (.interacting, 80), (.idle, 80), (.idle, 0)]) == 1)
        // Pulled again before the wall came to rest.
        #expect(shuffles([(.interacting, 80), (.decelerating, 75), (.interacting, 80), (.decelerating, 80), (.idle, 0)]) == 1)
        #expect(shuffles([(.interacting, 80), (.idle, 0), (.interacting, 80), (.idle, 0)]) == 2)
    }

    @Test func nothingElseShuffles() {
        // Too short, or pushed back before letting go.
        #expect(shuffles([(.interacting, 60), (.decelerating, 60), (.idle, 0)]) == 0)
        #expect(shuffles([(.interacting, 90), (.interacting, 20), (.decelerating, 20), (.idle, 0)]) == 0)
        // A fast scroll that bounces at the top, and one the app makes.
        #expect(shuffles([(.interacting, 0), (.decelerating, 0), (.decelerating, 120), (.idle, 0)]) == 0)
        #expect(shuffles([(.animating, 0), (.animating, 120), (.idle, 0)]) == 0)
    }

    @Test func theRingShowsOnlyForAPull() {
        var pull = Pull()
        _ = pull.change(to: .interacting)
        pull.move(to: 35)
        #expect(pull.progress == 0.5)
        _ = pull.change(to: .decelerating)
        #expect(pull.progress == 0)
    }
}
