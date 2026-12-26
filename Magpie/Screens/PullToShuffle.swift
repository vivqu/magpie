import SwiftUI

/// Tells a pull past the top from everything else a scroll view does. macOS has no pull to refresh of its own.
struct Pull: Equatable {
    /// How far the wall has to be pulled down.
    static let threshold: CGFloat = 70

    /// How far it's pulled down now.
    private(set) var distance: CGFloat = 0
    private var hasFingers = false
    /// Off from one pull until the wall has come to rest.
    private var isArmed = true

    /// From 0 to 1. Zero while it moves by itself, so a fast scroll to the top shows nothing.
    var progress: Double { hasFingers && isArmed ? min(1, distance / Self.threshold) : 0 }

    mutating func move(to distance: CGFloat) { self.distance = max(0, distance) }

    /// True when a pull was just let go far enough down.
    mutating func change(to phase: ScrollPhase) -> Bool {
        let isLetGo = hasFingers && phase != .interacting
        let fires = isLetGo && isArmed && distance >= Self.threshold
        // Also ready when a new pull starts at the top, for a wall that came to rest as it was let go.
        let startsAtRest = !hasFingers && phase == .interacting && distance < 1
        hasFingers = phase == .interacting
        if fires { isArmed = false } else if phase == .idle || startsAtRest { isArmed = true }
        return fires
    }
}

/// Kept apart from the wall, so pulling redraws only the ring.
@Observable final class PullState { var pull = Pull() }

/// Fills up in the space that opens above the tiles.
struct PullRing: View {
    let state: PullState

    var body: some View {
        let pull = state.pull
        ProgressView(value: pull.progress)
            .progressViewStyle(.circular)
            .controlSize(.small)
            .opacity(pull.progress > 0.1 ? 1 : 0)
            .frame(maxWidth: .infinity)
            .frame(height: max(0, pull.distance) + Theme.Size.wallGap)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension FocusedValues {
    /// Set while Explore is in front.
    @Entry var shuffleExplore: (() -> Void)?
}

/// For a mouse that can't pull past the top, and for VoiceOver.
struct ShuffleCommand: Commands {
    @FocusedValue(\.shuffleExplore) private var shuffle

    var body: some Commands {
        CommandGroup(before: .toolbar) {
            Button("Shuffle Explore") { shuffle?() }
                .keyboardShortcut("r")
                .disabled(shuffle == nil)
            Divider()
        }
    }
}
