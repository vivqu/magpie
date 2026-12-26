import Foundation
import MagpieCore
import SwiftData

typealias Item = SchemaV4.Item
typealias Price = SchemaV4.Price
typealias ItemImage = SchemaV4.ItemImage
typealias ItemLink = SchemaV4.ItemLink
typealias CatalogImport = SchemaV4.CatalogImport

/// The current shape of the stored data. Once a version is in use, a change gets a new version and a step in MigrationPlan.
enum SchemaV4: VersionedSchema {
    static let versionIdentifier = Schema.Version(4, 0, 0)
    static let models: [any PersistentModel.Type] = [
        Item.self, Price.self, ItemImage.self, ItemLink.self, CatalogImport.self,
    ]

    @Model
    final class Item {
        /// The id from catalog.csv. Nil for items added in the app.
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
        /// True once Vivian has uploaded an image or picked which one goes first.
        var imageChosen: Bool = false

        @Relationship(deleteRule: .cascade, inverse: \Price.item) var price: Price?
        /// In no particular order. Use orderedImages.
        @Relationship(deleteRule: .cascade, inverse: \ItemImage.item) var images: [ItemImage] = []
        @Relationship(deleteRule: .cascade, inverse: \ItemLink.from) var linksOut: [ItemLink] = []
        @Relationship(deleteRule: .cascade, inverse: \ItemLink.to) var linksIn: [ItemLink] = []

        /// The photos in use, main one first.
        var orderedImages: [ItemImage] { images.filter { !$0.isUnused }.sorted { $0.order < $1.order } }
        /// Photos from the shop that were left out. Only their addresses and small copies are kept.
        var unusedImages: [ItemImage] { images.filter(\.isUnused).sorted { $0.order < $1.order } }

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
        /// True for a price Vivian gave. Nothing but Vivian may replace it.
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
        /// True for an image Vivian uploaded, false for one from the shop's page.
        var isUploaded: Bool = false
        /// True for a shop photo that isn't needed, such as a close-up or another color. It can be added back in Edit.
        var isUnused: Bool = false
        /// True when the shop put an award badge or a sticker on the photo, which a cutout would keep.
        var hasBadge: Bool = false
        /// Width over height, and how it sits on Explore. Nil until it's been looked at.
        var shape: Double?
        var tileFit: String?
        /// True once removing the background has been tried.
        var cutoutChecked: Bool = false
        /// True when Vivian prefers the photo as it came.
        var showsOriginal: Bool = false
        var item: Item?

        /// The file to show: the cutout, unless there isn't one or Vivian prefers the original.
        var shownFile: String { showsOriginal ? originalFile : cutoutFile ?? originalFile }

        init(originalFile: String, cutoutFile: String? = nil, sourceURL: String? = nil, order: Int, isGenerated: Bool = false,
             isUploaded: Bool = false, isUnused: Bool = false, hasBadge: Bool = false) {
            self.originalFile = originalFile
            self.cutoutFile = cutoutFile
            self.sourceURL = sourceURL
            self.order = order
            self.isGenerated = isGenerated
            self.isUploaded = isUploaded
            self.isUnused = isUnused
            self.hasBadge = hasBadge
        }
    }

    /// A link between two related items.
    @Model
    final class ItemLink {
        var madeByMaggie: Bool
        /// True once Vivian has removed it. It's kept so Maggie never suggests it again.
        var isRemoved: Bool = false
        var from: Item?
        var to: Item?

        init(from: Item, to: Item, madeByMaggie: Bool) {
            self.from = from
            self.to = to
            self.madeByMaggie = madeByMaggie
        }
    }

    /// Marks that the catalog has been imported, so it never runs again on the same storage.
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
        let photos = images.flatMap { [$0.originalFile, $0.cutoutFile].compactMap { $0 } }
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
    static let schemas: [any VersionedSchema.Type] = [SchemaV1.self, SchemaV2.self, SchemaV3.self, SchemaV4.self]
    static let stages: [MigrationStage] = [
        .lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self),
        .lightweight(fromVersion: SchemaV2.self, toVersion: SchemaV3.self),
        .lightweight(fromVersion: SchemaV3.self, toVersion: SchemaV4.self),
    ]
}
