import SwiftUI

/// What moves and how, in one place. With Reduce Motion on, everything goes straight to where it ends up.
enum Movement {
    /// The main picture and the related ones around it.
    static func related(reduceMotion: Bool) -> Animation? { reduceMotion ? nil : .smooth(duration: 0.4) }

    /// Explore's new order fading in over the old one.
    static func wallShuffled(reduceMotion: Bool) -> Animation? { reduceMotion ? nil : .easeInOut(duration: 0.25) }

    /// The wall going back up after a pull.
    static func wallLetGo(reduceMotion: Bool) -> Animation? { reduceMotion ? nil : .smooth(duration: 0.3) }

    /// One turn after another, while a background is being removed.
    static func working(reduceMotion: Bool) -> Animation? { reduceMotion ? nil : .linear(duration: 1).repeatForever(autoreverses: false) }

    // Photos in Edit.
    static func photosMakingRoom(reduceMotion: Bool) -> Animation? { reduceMotion ? nil : .snappy(duration: 0.2) }
    static func photoLifting(reduceMotion: Bool) -> Animation? { reduceMotion ? nil : .snappy(duration: 0.15) }
    static func liftedScale(reduceMotion: Bool) -> CGFloat { reduceMotion ? 1 : 1.06 }

    /// The magpie going behind the photo box on the first add page.
    static func photoDropped(reduceMotion: Bool) -> Animation? { reduceMotion ? nil : .easeInOut(duration: 0.35) }

    /// Gone before it comes out on the other side.
    static func magpieLeaving(reduceMotion: Bool) -> Animation? { reduceMotion ? nil : .easeOut(duration: 0.12) }

    // The loading screen.
    static func loadingFade(reduceMotion: Bool) -> Animation? { reduceMotion ? nil : .easeOut(duration: 0.35) }

    static func loadingDrift(_ motion: LoadingScreen.Motion, hasScrolled: Bool, reduceMotion: Bool) -> CGFloat {
        guard motion == .columns, !reduceMotion else { return 0 }
        return hasScrolled ? -Theme.Space.section : Theme.Space.form
    }

    /// Whether a tile on the loading screen shows yet.
    static func isLoadingTileShown(_ index: Int, _ motion: LoadingScreen.Motion, progress: Double, reduceMotion: Bool) -> Bool {
        motion == .columns || reduceMotion || progress * 6 >= Double(index)
    }

    static func areColumnsShown(_ motion: LoadingScreen.Motion, hasAppeared: Bool, reduceMotion: Bool) -> Bool {
        motion != .columns || reduceMotion || hasAppeared
    }
}
