import SwiftUI

/// What moves and how, in one place. With Reduce Motion on, everything goes straight to where it ends up.
enum Movement {
    /// The main picture and the related ones around it.
    static func related(reduceMotion: Bool) -> Animation? { reduceMotion ? nil : .smooth(duration: 0.4) }

    /// Explore's new order fading in over the old one.
    static func wallShuffled(reduceMotion: Bool) -> Animation? { reduceMotion ? nil : .easeInOut(duration: 0.25) }

    /// The wall scrolling to the top, from wherever it is.
    static func wallToTop(reduceMotion: Bool) -> Animation? { reduceMotion ? nil : .smooth(duration: 0.5) }

    /// The wall going back up after a pull.
    static func wallLetGo(reduceMotion: Bool) -> Animation? { reduceMotion ? nil : .smooth(duration: 0.3) }

    /// One turn after another, while a background is being removed.
    static func working(reduceMotion: Bool) -> Animation? { reduceMotion ? nil : .linear(duration: 1).repeatForever(autoreverses: false) }

    /// An item's page going on by itself after a swipe, at the speed the fingers had. Any faster than this and it would go too far.
    static func pageLetGo(speed: CGFloat, distance: CGFloat) -> Animation {
        .interpolatingSpring(duration: 0.3, bounce: 0, initialVelocity: min(max(0, speed) / max(distance, 1), 20))
    }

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

    /// Whether a tile on the loading screen shows yet.
    static func isLoadingTileShown(_ index: Int, progress: Double, reduceMotion: Bool) -> Bool {
        reduceMotion || progress * 6 >= Double(index)
    }
}
