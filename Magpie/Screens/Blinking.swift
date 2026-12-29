import SwiftUI

/// When the magpie on the first add page blinks: now and then, and sometimes twice.
enum Blink {
    /// One blink, in seconds: a third to shut, a moment shut, and a third to open.
    static let time = 0.15
    /// Between the two of a double blink.
    static let gap = 0.1

    /// How long until the next one, and how many times it blinks then.
    static func next(using random: inout some RandomNumberGenerator) -> (wait: Double, times: Int) {
        (.random(in: 3...7, using: &random), Int.random(in: 0..<4, using: &random) == 0 ? 2 : 1)
    }

    /// Blinks until the task is cancelled. `shut` goes from 0 to 1 and back.
    @MainActor static func keepOn(_ shut: Binding<Double>) async {
        var random = SystemRandomNumberGenerator()
        while !Task.isCancelled {
            let next = next(using: &random)
            guard (try? await Task.sleep(for: .seconds(next.wait))) != nil else { return }
            for _ in 0..<next.times {
                withAnimation(.easeOut(duration: time / 3)) { shut.wrappedValue = 1 }
                try? await Task.sleep(for: .seconds(time * 2 / 3))
                withAnimation(.easeIn(duration: time / 3)) { shut.wrappedValue = 0 }
                try? await Task.sleep(for: .seconds(time / 3 + gap))
            }
        }
    }
}

/// Blinks over an eye in a drawing, which is left as it is. Nothing is drawn in between.
struct BlinkingEye: View {
    let isOn: Bool
    /// The eye's size, from its middle.
    let radius: CGFloat
    /// How the head is tilted.
    let tilt: Angle
    @State private var shut = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Lid(shut: shut, radius: radius, tilt: tilt)
            .task(id: isOn && !reduceMotion) {
                shut = 0
                guard isOn, !reduceMotion else { return }
                await Blink.keepOn($shut)
            }
    }

    struct Lid: View, Animatable {
        /// From 0 to 1.
        nonisolated var shut: Double
        let radius: CGFloat
        let tilt: Angle
        nonisolated var animatableData: Double {
            get { shut }
            set { shut = newValue }
        }

        var body: some View {
            Canvas { context, size in
                guard shut > 0.01 else { return }
                context.translateBy(x: size.width / 2, y: size.height / 2)
                context.rotate(by: tilt)
                func circle(_ radius: CGFloat) -> Path { Path(ellipseIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2)) }
                // The head's own ink over the drawn eye, and what's left of the eye on top.
                context.fill(circle(radius * 1.1), with: .color(Theme.Colors.ink))
                context.scaleBy(x: 1, y: max(0.12, 1 - shut))
                context.fill(circle(radius), with: .color(Theme.Colors.paper))
                if shut < 0.8 { context.fill(circle(radius * 0.53), with: .color(Theme.Colors.ink)) }
            }
            .frame(width: radius * 3, height: radius * 3)
        }
    }
}
