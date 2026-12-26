import SwiftUI
import Testing
@testable import Magpie

@Suite struct PosedMagpieTests {
    @Test func itLooksUpOnceAndKeepsLooking() {
        let poses = stride(from: 0, through: 6, by: 1.0 / 60).map(MagpiePose.lookingUp)
        #expect(poses[0] == MagpiePose() && poses.last?.head == -34)
        #expect(zip(poses, poses.dropFirst()).allSatisfy { $1.head <= $0.head && $0.head - $1.head < 3 })
        // One blink, and it's over before the magpie is left alone.
        #expect(zip(poses, poses.dropFirst()).filter { $0.shut == 0 && $1.shut > 0 }.count == 1)
        #expect(MagpiePose.lookingUp(at: MagpiePose.lookedUp) == MagpiePose.lookingUp(at: 60))
    }

    @Test func itLeansOverTheSpotTwiceWithoutAJump() {
        let poses = stride(from: 0, through: 12, by: 1.0 / 60).map(MagpiePose.searching)
        #expect(zip(poses, poses.dropFirst()).allSatisfy { abs($0.lean - $1.lean) < 3 && abs($0.head - $1.head) < 3 })
        #expect(zip(poses, poses.dropFirst()).filter { $0.lean == 0 && $1.lean > 0 }.count == 4)
        #expect(MagpiePose.leaningOver.lean == 24 && MagpiePose.leaningOver.shut == 0)
    }
}
