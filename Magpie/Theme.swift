import SwiftUI

/// Every color, font and measurement in the app. These are the gray wireframe values.
/// The design pass in milestone 6 changes the values here to the ones in DESIGN.md.
enum Theme {
    enum Colors {
        static let paper = Color(hex: 0xFFFFFF)
        static let tile = Color(hex: 0xF4F4F6)
        static let line = Color(hex: 0xD6D6DA)
        /// Behind the large image in Edit.
        static let imageArea = Color(hex: 0xECECEF)
        static let edge = Color(hex: 0x8D8D92)
        static let inkSoft = Color(hex: 0x5F5F64)
        static let ink = Color(hex: 0x1D1D1F)
        /// Behind cutouts on Explore, and nowhere else.
        static func light(_ color: TileColor) -> Color { Color(hex: color.hex) }
    }

    enum Fonts {
        static let question = Font.system(size: 40, weight: .semibold)
        static let link = Font.system(size: 22)
        static let price = Font.system(size: 18).monospacedDigit()
        static let title = Font.system(size: 30, weight: .semibold)
        static let itemPrice = Font.system(size: 20).monospacedDigit()
        static let formPrice = Font.system(size: 20, weight: .semibold).monospacedDigit()
        static let body = Font.system(size: 15)
        static let filter = Font.system(size: 13)
        static let filterChevron = Font.system(size: 9)
        static let notice = Font.system(size: 17)
        static let formButton = Font.system(size: 17, weight: .semibold)
        static let control = Font.system(size: 14)
        static let controlSelected = Font.system(size: 14, weight: .semibold)
        static let caption = Font.system(size: 13)
        static let tag = Font.system(size: 11, weight: .semibold)
        static let plusIcon = Font.system(size: 18)
        static let backIcon = Font.system(size: 16, weight: .medium)
        static let removeIcon = Font.system(size: 10, weight: .medium)
        static let chevronIcon = Font.system(size: 12, weight: .semibold)
    }

    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 20
        static let xxl: CGFloat = 28
        static let form: CGFloat = 40
        static let section: CGFloat = 56
    }

    enum Size {
        static let window = CGSize(width: 1280, height: 800)
        static let minimumWindow = CGSize(width: 900, height: 600)
        static let line: CGFloat = 1
        /// Around the photo that's showing, and a field being typed in.
        static let outline: CGFloat = 2
        static let button: CGFloat = 44
        static let filterBar: CGFloat = 44
        static let relatedRow: CGFloat = 32
        static let matchImage: CGFloat = 40
        static let cellHeight: CGFloat = 283
        /// Gives five columns at 1280, more in a wider window and fewer in a narrower one.
        static let minimumCellWidth: CGFloat = 230
        static let placeholder: CGFloat = 120
        static let cellImage = CGSize(width: 200, height: 160)
        static let detailsColumn: CGFloat = 364
        static let missingImage = CGSize(width: 360, height: 440)
        static let photoTile = CGSize(width: 68, height: 68)
        /// The × on a photo, how far it is from the corner, and the larger area around it that takes a click.
        static let removeMark: CGFloat = 9
        static let removeLine: CGFloat = 1.25
        static let removeLineHover: CGFloat = 1.75
        static let removeInset: CGFloat = 8
        static let removeArea: CGFloat = 24
        static let formLabel: CGFloat = 144
        static let formRow: CGFloat = 52
        static let priceField: CGFloat = 34
        static let waitingBar: CGFloat = 14
        static let addColumn: CGFloat = 640
        static let addDropArea: CGFloat = 200
        /// Four columns at 1280.
        static let minimumTile: CGFloat = 270
        static let wallGap: CGFloat = 20
        /// Room around a cutout on the wall, as a share of its tile.
        static let tileInset: CGFloat = 0.12
        static let loadingTile: CGFloat = 156
        static let loadingBird: CGFloat = 118
        static let settingsWidth: CGFloat = 660
        static let settingsLabel: CGFloat = 150
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
