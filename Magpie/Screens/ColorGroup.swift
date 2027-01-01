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
        // Dark colors look black sooner than light ones look gray.
        if strength < (light < 12 ? 9 : light < 30 ? 6 : 4) {
            self = light < 30 ? .black : light > 82 ? .white : .gray
            return
        }
        switch hue {
        case 105..<185: self = .green
        case 185..<290: self = light > 82 && strength < 7 ? .white : .blue
        case 290..<335: self = light > 82 && strength < 7 ? .white : .purple
        // The rest is warm. Pale is cream or pink, dark or dull is brown.
        default:
            if light > 72, strength < 24 { self = .cream } else if (45..<105).contains(hue) { self = light > 55 && strength > 35 ? .yellow : .brown } else { self = light > 72 ? .cream : strength > 28 ? .red : .brown }
        }
    }
}

extension Item {
    /// Nil without a cutout, whose color is the only one that's known.
    var colorGroup: ColorGroup? { orderedImages.first?.nearColor.flatMap { ProductColor($0) }.map(ColorGroup.init) }
}
