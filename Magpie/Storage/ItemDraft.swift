import Foundation
import MagpieCore
import SwiftData

/// The Edit form's working copy. Nothing reaches the item until Save.
@MainActor @Observable
final class ItemDraft {
    struct Photo: Equatable, Identifiable {
        let file: String
        var id: String { file }
    }

    struct Fields: Equatable {
        var name: String
        var brand: String
        var buyIn: BuyIn
        var price: PriceDetails?
        var category: String
        var type: String
        var url: String
        var recommendedBy: String
        var recommendedByURL: String
        var details: String
        var notes: String
        var photos: [Photo]
        /// The photo shown first everywhere.
        var mainPhoto: String?
    }

    let item: Item
    var fields: Fields
    private let original: Fields
    private let files: ImageFiles
    private var uploads: Set<String> = []

    // The price row while it's being typed over.
    private(set) var isEditingPrice = false
    var priceText = ""
    var priceCurrency = "USD"

    private(set) var message = ""

    init(_ item: Item, files: ImageFiles = .shared) {
        self.item = item
        self.files = files
        let photos = item.orderedImages.map { Photo(file: $0.originalFile) }
        let fields = Fields(
            name: item.name, brand: item.brand, buyIn: item.buyIn, price: item.price?.details, category: item.category,
            type: item.type, url: item.url ?? "", recommendedBy: item.recommendedBy,
            recommendedByURL: item.recommendedByURL ?? "", details: item.details, notes: item.notes,
            photos: photos, mainPhoto: photos.first?.file)
        self.fields = fields
        original = fields
    }

    var hasChanges: Bool { fields != original || (isEditingPrice && typedPrice != .some(fields.price)) }

    // MARK: Price

    func startEditingPrice() {
        priceCurrency = fields.price?.originalCurrency ?? "USD"
        priceText = fields.price.map { "\($0.originalAmount)" } ?? ""
        isEditingPrice = true
    }

    /// Outer nil: what's typed isn't an amount. Inner nil: the field is empty, so there's no price.
    var typedPrice: PriceDetails?? {
        if priceText.trimmingCharacters(in: .whitespaces).isEmpty { return .some(nil) }
        guard let amount = Prices.typed(priceText) else { return nil }
        return .some(Prices.edited(original.price, amount: amount, currency: priceCurrency))
    }

    @discardableResult
    func keepPrice() -> Bool {
        guard isEditingPrice else { return true }
        guard let price = typedPrice else {
            message = "The price isn’t an amount."
            return false
        }
        fields.price = price
        isEditingPrice = false
        message = ""
        return true
    }

    func putOldPriceBack() {
        isEditingPrice = false
        message = ""
    }

    // MARK: Photos

    func add(_ data: Data) async {
        let files = files
        let name = try? await Task.detached { try files.save(data) }.value
        guard let name else {
            message = "That file isn’t an image Magpie can read."
            return
        }
        uploads.insert(name)
        fields.photos.append(Photo(file: name))
        fields.mainPhoto = name
        message = ""
    }

    func remove(_ photo: Photo) {
        fields.photos.removeAll { $0 == photo }
        if fields.mainPhoto == photo.file { fields.mainPhoto = fields.photos.first?.file }
    }

    // MARK: Finishing

    /// Returns false, with a message, when something needs fixing first.
    func save() -> Bool {
        guard keepPrice() else { return false }
        func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

        let name = trimmed(fields.name)
        let category = trimmed(fields.category)
        guard !name.isEmpty else { return fail("The item needs a name.") }
        guard !category.isEmpty else { return fail("The item needs a category.") }
        let url = trimmed(fields.url).isEmpty ? nil : WebLink.tidy(fields.url)
        guard url != nil || trimmed(fields.url).isEmpty else { return fail("The link isn’t a web address.") }
        let recommendedByURL = trimmed(fields.recommendedByURL).isEmpty ? nil : WebLink.tidy(fields.recommendedByURL)
        guard recommendedByURL != nil || trimmed(fields.recommendedByURL).isEmpty else {
            return fail("The link to the post isn’t a web address.")
        }

        item.name = name
        item.brand = trimmed(fields.brand)
        item.buyIn = fields.buyIn
        item.category = category
        item.type = trimmed(fields.type)
        item.url = url
        item.recommendedBy = trimmed(fields.recommendedBy)
        item.recommendedByURL = recommendedByURL
        item.details = trimmed(fields.details)
        item.notes = trimmed(fields.notes)
        savePrice()
        let removed = savePhotos()

        do {
            try item.modelContext?.save()
        } catch {
            item.modelContext?.rollback()
            return fail("Couldn’t save. \(error.localizedDescription)")
        }
        // Files go only once the change is safely stored.
        let kept = Set(fields.photos.map(\.file))
        removed.union(uploads.subtracting(kept)).forEach(files.delete)
        return true
    }

    /// Throws away the changes, and any image uploaded along the way.
    func discard() {
        uploads.forEach(files.delete)
        uploads = []
    }

    private func fail(_ text: String) -> Bool {
        message = text
        return false
    }

    private func savePrice() {
        guard fields.price != original.price else { return }
        if let old = item.price { item.modelContext?.delete(old) }
        item.price = fields.price.map { Price($0, isEnteredByHand: true) }
    }

    private func savePhotos() -> Set<String> {
        guard fields.photos != original.photos || fields.mainPhoto != original.mainPhoto else { return [] }
        let kept = Set(fields.photos.map(\.file))
        let removed = Set(original.photos.map(\.file)).subtracting(kept)
        for image in item.images where removed.contains(image.originalFile) {
            item.images.removeAll { $0 === image }
            item.modelContext?.delete(image)
        }
        for photo in fields.photos where uploads.contains(photo.file) {
            item.images.append(ItemImage(originalFile: photo.file, order: item.images.count, isUploaded: true))
        }
        let main = fields.mainPhoto
        let sorted = item.images.sorted {
            ($0.originalFile == main ? -1 : $0.order) < ($1.originalFile == main ? -1 : $1.order)
        }
        for (order, image) in sorted.enumerated() { image.order = order }
        item.imageChosen = true
        return removed
    }
}
