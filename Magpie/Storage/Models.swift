import Foundation
import MagpieCore
import SwiftData

typealias Item = SchemaV7.Item
typealias Price = SchemaV7.Price
typealias ItemImage = SchemaV7.ItemImage
typealias ItemLink = SchemaV7.ItemLink
typealias CatalogImport = SchemaV7.CatalogImport

/// The current shape of the stored data. Once a version is in use, a change gets a new version and a step in MigrationPlan.
enum SchemaV7: VersionedSchema {
    static let versionIdentifier = Schema.Version(7, 0, 0)
    static let models: [any PersistentModel.Type] = [
        Item.self, Price.self, ItemImage.self, ItemLink.self, CatalogImport.self,
    ]

    @Model
    final class Item {
        /// The id from a CSV file. Nil for items added in the app.
        var catalogID: String?
        /// Position in the collection. The import follows the order of the file.
        var position: Int
        var name: String
        var brand: String
        var category: String
        var type: String
        var url: String?
        var details: String
        var notes: String
        var recommendedBy: String
        var recommendedByURL: String?
        private(set) var buyInValue: String
        /// Nil when nobody knows, as for everything in the first import.
        var dateAdded: Date?
        /// When the item's page was last asked for photos. Nil means never, so it's only done once.
        var photosTried: Date?
        /// True once the user has uploaded an image or picked which one goes first.
        var imageChosen: Bool = false
        /// True for something the user has, which shows on Collection. What they only want shows on Saved.
        /// For an owned item, the price is what was paid, the link is its product page, and Buy in is where it was bought.
        var isOwned: Bool = false
        var size: String = ""
        /// How it fits, in the user's own words.
        var fit: String = ""
        var dateBought: Date?

        @Relationship(deleteRule: .cascade, inverse: \Price.item) var price: Price?
        /// In no particular order. Use orderedImages.
        @Relationship(deleteRule: .cascade, inverse: \ItemImage.item) var images: [ItemImage] = []
        @Relationship(deleteRule: .cascade, inverse: \ItemLink.from) var linksOut: [ItemLink] = []
        @Relationship(deleteRule: .cascade, inverse: \ItemLink.to) var linksIn: [ItemLink] = []

        /// Main photo first.
        var orderedImages: [ItemImage] { images.filter { !$0.isUnused }.sorted { $0.order < $1.order } }

        var buyIn: BuyIn {
            get { BuyIn(rawValue: buyInValue) ?? .anywhere }
            set { buyInValue = newValue.rawValue }
        }

        init(
            catalogID: String? = nil, position: Int, name: String, brand: String = "", category: String, type: String = "",
            url: String? = nil, details: String = "", notes: String = "", recommendedBy: String = "",
            recommendedByURL: String? = nil, buyIn: BuyIn = .anywhere, dateAdded: Date? = nil
        ) {
            self.catalogID = catalogID
            self.position = position
            self.name = name
            self.brand = brand
            self.category = category
            self.type = type
            self.url = url
            self.details = details
            self.notes = notes
            self.recommendedBy = recommendedBy
            self.recommendedByURL = recommendedByURL
            self.buyInValue = buyIn.rawValue
            self.dateAdded = dateAdded
        }
    }

    @Model
    final class Price {
        var originalAmount: Decimal
        var originalCurrency: String
        var exchangeRate: Decimal?
        /// yyyy-MM-dd
        var rateDay: String?
        /// Nil until the price has been converted.
        var usd: Decimal?
        /// True for a price the user gave. Nothing but the user may replace it.
        var isEnteredByHand: Bool = false
        var item: Item?

        var details: PriceDetails {
            PriceDetails(originalAmount: originalAmount, originalCurrency: originalCurrency,
                         exchangeRate: exchangeRate, rateDay: rateDay, usd: usd)
        }

        init(_ details: PriceDetails, isEnteredByHand: Bool = false) {
            self.isEnteredByHand = isEnteredByHand
            originalAmount = details.originalAmount
            originalCurrency = details.originalCurrency
            exchangeRate = details.exchangeRate
            rateDay = details.rateDay
            usd = details.usd
        }
    }

    /// The files themselves live in the app's Images folder, see ImageFiles. Only their names are stored here.
    @Model
    final class ItemImage {
        var originalFile: String
        var cutoutFile: String?
        var sourceURL: String?
        var order: Int
        var isGenerated: Bool
        /// True for an image the user uploaded, false for one from the shop's page.
        var isUploaded: Bool = false
        /// True for a photo Maggie left out, from when Magpie still kept those. An old backup can have some.
        var isUnused: Bool = false
        /// True when the shop put an award badge or a sticker on the photo, which a cutout would keep.
        var hasBadge: Bool = false
        /// Width over height, and how it sits on Explore. Nil until it's been looked at.
        var shape: Double?
        var tileFit: String?
        /// The tile color closest to the product's own, or "none". Nil until it's been looked at.
        var nearColor: String?
        /// True once removing the background has been tried.
        var cutoutChecked: Bool = false
        /// True when the user prefers the photo as it came.
        var showsOriginal: Bool = false
        /// The photo as it was before the sparkle removed its background, in Images/Originals. It's never shown as a
        /// photo of the item, only put back in Edit.
        var keptFile: String?
        var keptSourceURL: String?
        var keptIsUploaded: Bool = false
        var item: Item?

        /// Every file that belongs to this photo.
        var allFiles: [String] { [originalFile, cutoutFile, keptFile].compactMap { $0 } }

        /// The file to show: the cutout, unless there isn't one or the user prefers the original.
        var shownFile: String { showsOriginal ? originalFile : cutoutFile ?? originalFile }

        init(originalFile: String, cutoutFile: String? = nil, sourceURL: String? = nil, order: Int, isGenerated: Bool = false,
             isUploaded: Bool = false, hasBadge: Bool = false) {
            self.originalFile = originalFile
            self.cutoutFile = cutoutFile
            self.sourceURL = sourceURL
            self.order = order
            self.isGenerated = isGenerated
            self.isUploaded = isUploaded
            self.hasBadge = hasBadge
        }
    }

    /// A link between two related items.
    @Model
    final class ItemLink {
        var madeByMaggie: Bool
        /// True once the user has removed it. It's kept so Maggie never suggests it again.
        var isRemoved: Bool = false
        var from: Item?
        var to: Item?

        init(from: Item, to: Item, madeByMaggie: Bool) {
            self.from = from
            self.to = to
            self.madeByMaggie = madeByMaggie
        }
    }

    /// No longer used. Early versions came with a catalog and noted its import here. It stays so existing collections open without a change to their storage.
    @Model
    final class CatalogImport {
        var date: Date
        var itemCount: Int
        /// One line for each row that was left out.
        var failures: [String]

        init(date: Date, itemCount: Int, failures: [String]) {
            self.date = date
            self.itemCount = itemCount
            self.failures = failures
        }
    }
}

extension Item {
    /// Removes the item with its price, links and photos. Backups aren't touched.
    func delete(files: ImageFiles = .shared) throws {
        guard let context = modelContext else { return }
        let photos = images.flatMap(\.allFiles)
        context.delete(self)
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        // Files go only once the change is safely stored.
        photos.forEach(files.delete)
    }
}

enum MigrationPlan: SchemaMigrationPlan {
    static let schemas: [any VersionedSchema.Type] = [SchemaV1.self, SchemaV2.self, SchemaV3.self, SchemaV4.self, SchemaV5.self, SchemaV6.self, SchemaV7.self]
    static let stages: [MigrationStage] = [
        .lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self),
        .lightweight(fromVersion: SchemaV2.self, toVersion: SchemaV3.self),
        .lightweight(fromVersion: SchemaV3.self, toVersion: SchemaV4.self),
        .lightweight(fromVersion: SchemaV4.self, toVersion: SchemaV5.self),
        .lightweight(fromVersion: SchemaV5.self, toVersion: SchemaV6.self),
        .lightweight(fromVersion: SchemaV6.self, toVersion: SchemaV7.self),
    ]
}
