import SwiftUI

/// Every color, font and measurement in the app, as DESIGN.md has them.
enum Theme {
    enum Colors {
        static let paper = Color(hex: 0xFDFBF7)
        static let tile = Color(hex: 0xF4EEE1)
        static let line = Color(hex: 0xDED6C3)
        /// Behind the large image in Edit.
        static let imageArea = Color(hex: 0xF4EEE1)
        /// Beside a narrow photo in the form's row, so its marks sit on something.
        static let photoBack = Color(hex: 0xE3E3E4)
        static let edge = Color(hex: 0x8C877E)
        static let inkSoft = Color(hex: 0x5F5B55)
        static let ink = Color(hex: 0x1D1D1F)
        /// Around a photo that OpenAI couldn't change.
        static let problem = Color(hex: 0xC62F21)
        /// Behind cutouts on Explore, and nowhere else.
        static func shade(_ color: TileColor) -> Color { Color(hex: color.hex) }
    }

    enum Fonts {
        /// New York, the system serif, is for the question and titles only.
        static let question = Font.system(size: 40, design: .serif)
        static let link = Font.system(size: 18)
        static let price = Font.system(size: 18).monospacedDigit()
        static let title = Font.system(size: 26, design: .serif)
        static let formPrice = Font.system(size: 18, weight: .semibold).monospacedDigit()
        static let body = Font.system(size: 15)
        static let calendar = Font.system(size: 15).monospacedDigit()
        static let calendarArrow = Font.system(size: 10)
        static let filter = Font.system(size: 13)
        static let filterChevron = Font.system(size: 9)
        static let bodyStrong = Font.system(size: 15, weight: .semibold)
        static let control = Font.system(size: 14)
        static let notice = Font.system(size: 14).italic()
        static let controlSelected = Font.system(size: 14, weight: .semibold)
        static let caption = Font.system(size: 13)
        /// Words to copy for Claude.
        static let prompt = Font.system(size: 12, design: .monospaced)
        static let tag = Font.system(size: 11, weight: .semibold)
        static let plusIcon = Font.system(size: 18)
        static let backIcon = Font.system(size: 16, weight: .medium)
        static let closeIcon = Font.system(size: 11, weight: .medium)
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
        /// Added between lines of body text, for 22 from one to the next.
        static let bodyLeading: CGFloat = 4
        /// Around the photo that's showing, and a field being typed in.
        static let outline: CGFloat = 2
        static let button: CGFloat = 44
        static let filterBar: CGFloat = 44
        static let relatedRow: CGFloat = 32
        static let matchImage: CGFloat = 40
        /// Says whether a related item is owned.
        static let dot: CGFloat = 8
        static let sizedImage: CGFloat = 52
        /// The scroll bar beside the matches.
        static let matchBar: CGFloat = 4
        static let cellHeight: CGFloat = 283
        /// Added to every cell when search results say where they match: two lines of caption.
        static let cellNote: CGFloat = 38
        /// Gives five columns at 1280, more in a wider window and fewer in a narrower one.
        static let minimumCellWidth: CGFloat = 230
        /// Gives Collection six squares across at 1280, and more in a wider window.
        static let minimumSquare: CGFloat = 200
        static let squareHeight: CGFloat = 242
        static let squareImage = CGSize(width: 164, height: 196)
        static let placeholder: CGFloat = 120
        static let cellImage = CGSize(width: 200, height: 160)
        static let detailsColumn: CGFloat = 364
        /// The least room for a message beside the form's buttons, over two lines.
        static let notice: CGFloat = 170
        /// The rows on an owned item's page.
        static let ownedRow: CGFloat = 46
        static let missingImage = CGSize(width: 360, height: 440)
        static let photoTile = CGSize(width: 68, height: 68)
        /// The × on a photo, how far it is from the corner, and the larger area around it that takes a click.
        static let removeMark: CGFloat = 9
        static let removeLine: CGFloat = 1.25
        static let removeLineHover: CGFloat = 1.75
        static let removeInset: CGFloat = 8
        static let removeArea: CGFloat = 24
        static let workingRing: CGFloat = 11
        /// The height of the sparkle or the ring above the words in the cover box.
        static let coverMark: CGFloat = 18
        /// The edge of a box that takes a photo.
        static let dashed = StrokeStyle(lineWidth: line, dash: [4, 3])
        /// How much of a photo shows while its background is being removed.
        static let workingOpacity = 0.4
        static let formLabel: CGFloat = 128
        static let formRow: CGFloat = 52
        static let priceField: CGFloat = 34
        static let waitingBar: CGFloat = 14
        /// The sheet for "I bought it".
        static let boughtSheet: CGFloat = 480
        static let boughtPhoto = CGSize(width: 96, height: 104)
        static let boughtLabel: CGFloat = 110
        /// A day in the calendar for the day bought, and how much of one after today shows.
        static let calendarDay = CGSize(width: 30, height: 27)
        static let futureOpacity = 0.4
        static let addColumn: CGFloat = 640
        static let addDropArea: CGFloat = 200
        /// The space each photo has on the first add page once there are four or more.
        static let findTile: CGFloat = 96
        static let hintLine: CGFloat = 18
        /// The height of the magpie's drawing on the first add page.
        static let addBird: CGFloat = 172
        /// Four columns at 1280.
        static let minimumTile: CGFloat = 270
        static let wallGap: CGFloat = 20
        /// How large a unit of the eye's drawing is.
        static let pullEye: CGFloat = 0.5
        /// Room around a cutout on the wall, as a share of its tile.
        static let tileInset: CGFloat = 0.12
        static let loadingTile: CGFloat = 156
        static let loadingBird: CGFloat = 118
        /// The magpie over an empty spot, when a search finds nothing.
        static let searchBird: CGFloat = 61
        /// The magpie on the screens of an empty collection.
        static let emptyBird: CGFloat = 72
        /// The part about bringing in a list, and what an import found.
        static let importColumn: CGFloat = 560
        static let smallButton: CGFloat = 36
        static let copyButton: CGFloat = 32
        static let promptLeading: CGFloat = 2
        /// The rows of a file that can't be read: about four and a half, and the column with their numbers.
        static let badRows: CGFloat = 178
        static let rowNumber: CGFloat = 72
        /// Room for the Settings window's title bar and a little space around it.
        static let settingsTitleBar: CGFloat = 60
        static let settingsWidth: CGFloat = 660
        /// The magpie on the line in Settings, and how far it can go.
        static let walkingBird: CGFloat = 46
        static let walkingRoom: CGFloat = 260
        static let settingsLabel: CGFloat = 150
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
