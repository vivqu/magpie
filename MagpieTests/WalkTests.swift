import Testing
@testable import Magpie

@Suite struct WalkTests {
    /// Many walks, one after another.
    private func walks(_ count: Int = 300, room: Double = 200) -> [Walk] {
        var random = SystemRandomNumberGenerator()
        var (place, facing) = (100.0, -1.0)
        return (0..<count).map { _ in
            let walk = Walk.next(from: place, facing: facing, room: room, using: &random)
            (place, facing) = (walk.to, walk.ends)
            return walk
        }
    }

    @Test func itStaysOnItsPartOfTheLineAndGoesBothWays() {
        let walks = walks()
        #expect(walks.allSatisfy { (0...200).contains($0.to) && abs($0.to - $0.from) <= 45 && $0.to != $0.from })
        #expect(walks.contains { $0.ends == 1 } && walks.contains { $0.ends == -1 } && walks.contains { $0.look != nil })
        // Unhurried, and never the same twice.
        #expect(walks.allSatisfy { $0.rest >= 1.8 && abs($0.to - $0.from) / Double($0.steps) / $0.stepTime < 15 })
        #expect(Set(walks.map(\.duration)).count > 290)
    }

    /// Nothing jumps, and one foot is always on the line.
    @Test func itMovesSmoothly() {
        for walk in walks(40) {
            var last = walk.pose(at: 0)
            #expect(last.feet == [walk.from, walk.from] && last.facing == walk.faced)
            for moment in stride(from: 0, through: walk.duration, by: 1.0 / 60) {
                let pose = walk.pose(at: moment)
                #expect(abs(pose.feet[0] - last.feet[0]) < 1.5 && abs(pose.feet[1] - last.feet[1]) < 1.5 && abs(pose.facing - last.facing) < 0.3)
                #expect(pose.lifts.min() == 0 && abs(pose.feet[0] - pose.feet[1]) < 5.01)
                last = pose
            }
            #expect(walk.pose(at: walk.duration) == Walk.Pose(feet: [walk.to, walk.to], facing: walk.ends))
        }
    }
}
