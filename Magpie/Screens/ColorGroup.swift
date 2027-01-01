import Foundation
import simd

/// The colors Collection is sorted by, in the order they show.
nonisolated enum ColorGroup: String, CaseIterable, Identifiable, Sendable {
    case white, cream, yellow, red, brown, green, blue, purple, gray, black

    var id: Self { self }
    var label: String {
        switch self {
        case .white: "White"
        case .cream: "Cream and pink"
        case .yellow: "Yellow and orange"
        case .red: "Red"
        case .brown: "Brown"
        case .green: "Green"
        case .blue: "Blue"
        case .purple: "Purple"
        case .gray: "Gray"
        case .black: "Black"
        }
    }

    /// From a cutout's own color, by how light, how strong and which hue it is.
    init(_ product: ProductColor) {
        let lab = product.lab
        let (light, strength) = (lab.x, simd_length(SIMD2(lab.y, lab.z)))
        let angle = atan2(lab.z, lab.y) * 180 / .pi
        let hue = angle < 0 ? angle + 360 : angle
        // Dark colors look black sooner than light ones look gray, and a little green in a gray is hard to see.
        if strength < (light < 12 ? 9 : light < 30 || (105..<185).contains(hue) ? 6 : 4) {
            self = light < 30 ? .black : light > 79 ? .white : .gray
            return
        }
        let isPale = light > 82 && strength < 7
        switch hue {
        case 105..<185: self = .green
        case 185..<290: self = isPale ? .white : .blue
        // Navy leans to purple when it's nearly black.
        case 290..<335: self = isPale ? .white : light > 25 ? .purple : hue < 312 ? .blue : .brown
        // The rest is warm.
        case 45..<105: self = Self.warm(light: light, strength: strength, hue: hue)
        default: self = light > 60 && strength < 38 ? .cream : strength > 24 ? .red : .brown
        }
    }

    /// Yellow, orange, cream and brown differ in how light and strong they are. Olive is a brown here, and so is wood.
    private static func warm(light: Double, strength: Double, hue: Double) -> ColorGroup {
        // Thin gold, which the light on it makes paler.
        if hue >= 77, light > 62, light < 82, strength >= 17 { return .yellow }
        if light > 55, strength > 35 { return .yellow }
        if light > 72 { return strength < 24 ? .cream : .yellow }
        return hue < 48 && light > 60 ? .cream : .brown
    }
}

extension Item {
    /// Nil without a cutout, whose color is the only one that's known.
    var colorGroup: ColorGroup? { orderedImages.first?.nearColor.flatMap { ProductColor($0) }.map(ColorGroup.init) }
}
