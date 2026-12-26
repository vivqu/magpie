import SwiftUI

/// Every color, font and measurement in the app. These are the gray wireframe values.
/// The design pass in milestone 6 changes the values here to the ones in DESIGN.md.
enum Theme {
    enum Colors {
        static let paper = Color(hex: 0xFFFFFF)
        static let tile = Color(hex: 0xF4F4F6)
        static let line = Color(hex: 0xD6D6DA)
        static let edge = Color(hex: 0x8D8D92)
        static let inkSoft = Color(hex: 0x5F5F64)
        static let ink = Color(hex: 0x1D1D1F)
    }

    enum Fonts {
        static let price = Font.system(size: 18).monospacedDigit()
        static let body = Font.system(size: 15)
        static let filterLabel = Font.system(size: 17)
        static let filterValue = Font.system(size: 17, weight: .semibold)
        static let control = Font.system(size: 14)
        static let controlSelected = Font.system(size: 14, weight: .semibold)
        static let caption = Font.system(size: 13)
        static let tag = Font.system(size: 11, weight: .semibold)
        static let plusIcon = Font.system(size: 18)
        static let chevronIcon = Font.system(size: 12, weight: .semibold)
    }

    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 20
        static let xxl: CGFloat = 28
    }

    enum Size {
        static let window = CGSize(width: 1280, height: 800)
        static let minimumWindow = CGSize(width: 900, height: 600)
        static let line: CGFloat = 1
        static let filterBar: CGFloat = 60
        static let cellHeight: CGFloat = 283
        /// Gives five columns at 1280, more in a wider window and fewer in a narrower one.
        static let minimumCellWidth: CGFloat = 230
        static let placeholder: CGFloat = 120
        static let settingsWidth: CGFloat = 660
        static let settingsLabel: CGFloat = 150
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
