import Foundation
import MagpieCore
import SwiftData

/// The form's working copy, for an item being edited or a new one. Nothing reaches the collection until Save.
@MainActor @Observable
final class ItemDraft {
    struct Photo: Equatable, Identifiable {
        let file: String
        /// Where it came from, for a photo from the shop's page.
        var source: String?
        var isUploaded = false
        var hasBadge = false
        /// The photo without its background, when there is one.
        var cutout: String?
        var showsOriginal = false
        var id: String { file }
        /// The file to show.
        var shown: String { showsOriginal ? file : cutout ?? file }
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
        /// The first one is the main photo everywhere.
        var photos: [Photo]
        /// Photos from the shop that Maggie left out. Any of them can be added back.
        var unused: [Photo] = []
    }

    /// What the form is still waiting for while a page is read.
    enum Waiting: Hashable { case name, brand, price, type, details, photos }

    /// Nil for a new item, until it's saved.
    private(set) var item: Item?
    let isNew: Bool
    var fields: Fields
    private(set) var waiting: Set<Waiting> = []
    /// The saved item with the same link, if there is one.
    private(set) var duplicate: Item?
    /// True once a page has been tried and gave no name.
    private(set) var isUnread = false
    private var original: Fields
    private let context: ModelContext?
    private let files: ImageFiles
    /// Files made for this form, uploaded or from the page. They go again unless they're saved.
    private var newFiles: Set<String> = []
    /// The price as it was filled in, and whether Vivian gave it.
    private var filledPrice: (price: PriceDetails?, isByHand: Bool) = (nil, true)
    private var reading: Task<Void, Never>?
    private var isClosed = false
    /// True once Vivian has added, moved or removed a photo.
    private var hasArrangedPhotos = false
    /// True once Vivian has moved or removed one, so the order is theirs.
    private var hasOwnOrder = false
    /// Files being downloaded again.
    private(set) var returning: Set<String> = []
    private var undoManagers: [UndoManager] = []

    // The price row while it's being typed over.
    private(set) var isEditingPrice = false
    var priceText = ""
    var priceCurrency = "USD"
    /// The latest rate for the currency being typed.
    private var typedRate: (currency: String, rate: ExchangeRate)?

    private(set) var message = ""

    init(_ item: Item, files: ImageFiles = .shared) {
        self.item = item
        isNew = false
        context = item.modelContext
        self.files = files
        let fields = Self.fields(of: item)
        self.fields = fields
        original = fields
    }

    /// A new item, from a link or a photo.
    init(newIn context: ModelContext, link: String = "", files: ImageFiles = .shared) {
        isNew = true
        self.context = context
        self.files = files
        let fields = Fields(name: "", brand: "", buyIn: .anywhere, category: "", type: "", url: link, recommendedBy: "",
                        recommendedByURL: "", details: "", notes: "", photos: [])
        self.fields = fields
        original = fields
    }

    private static func fields(of item: Item) -> Fields {
        func photo(_ image: ItemImage) -> Photo {
            Photo(file: image.originalFile, source: image.sourceURL, isUploaded: image.isUploaded, hasBadge: image.hasBadge,
                  cutout: image.cutoutFile, showsOriginal: image.showsOriginal)
        }
        return Fields(
            name: item.name, brand: item.brand, buyIn: item.buyIn, price: item.price?.details, category: item.category,
            type: item.type, url: item.url ?? "", recommendedBy: item.recommendedBy,
            recommendedByURL: item.recommendedByURL ?? "", details: item.details, notes: item.notes,
            photos: item.orderedImages.map(photo), unused: item.unusedImages.map(photo))
    }

    var isReading: Bool { !waiting.isEmpty }
    var canSave: Bool { !isNew || (!isReading && !fields.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }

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
        let known = isNew ? filledPrice.price : original.price
        let rate = typedRate.flatMap { $0.currency == priceCurrency ? $0.rate : nil }
        return .some(Prices.edited(known, amount: amount, currency: priceCurrency, rate: rate))
    }

    /// Looks up the currency being typed, unless the price already has a rate for it.
    func loadRate(_ rate: @Sendable (String) async -> ExchangeRate?) async {
        let currency = priceCurrency
        guard currency != "USD", currency != fields.price?.originalCurrency || fields.price?.exchangeRate == nil,
              let found = await rate(currency), !isClosed else { return }
        typedRate = (currency, found)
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

    /// Adds photos to the end of the row, in the order given. Returns the last one.
    @discardableResult
    func add(_ images: [Data], undo: UndoManager? = nil) async -> String? {
        let files = files
        let names = await Task.detached { images.map { try? files.save($0) } }.value
        let saved = names.compactMap { $0 }
        guard !isClosed else {
            saved.forEach(files.delete)
            return nil
        }
        newFiles.formUnion(saved)
        arrange(saved.count == 1 ? "Add Photo" : "Add Photos", undo: undo) { $0.photos += saved.map { Photo(file: $0, isUploaded: true) } }
        let unread = names.count - saved.count
        message = switch unread {
        case 0: ""
        case 1: names.count == 1 ? "That file isn’t an image Magpie can read." : "One of those files isn’t an image Magpie can read."
        default: "\(unread) of those files aren’t images Magpie can read."
        }
        return saved.last
    }

    /// Deletes a photo and its web address once the item is saved. Until then it can be undone.
    func remove(_ photo: Photo, undo: UndoManager? = nil) {
        hasOwnOrder = true
        arrange("Remove Photo", undo: undo) { $0.photos.removeAll { $0.id == photo.id } }
    }

    /// Puts an unused photo back at the end of the row, downloading it again if only its small copy is here.
    func use(_ photo: Photo, undo: UndoManager? = nil, image: @Sendable (URL) async -> Data? = ShopReader.live.image) async {
        guard !returning.contains(photo.file) else { return }
        if !files.exists(photo.file) {
            returning.insert(photo.file)
            defer { returning.remove(photo.file) }
            let files = files
            let data = if let url = photo.source.flatMap({ URL(string: $0) }) { await image(url) } else { Data?.none }
            let isBack = await Task.detached { (try? data.map { try files.restore($0, as: photo.file) }) ?? false }.value
            guard !isClosed else { return isBack ? files.deleteOriginal(photo.file) : () }
            guard isBack else {
                message = "The shop no longer has that photo."
                return
            }
            ImageCache.photoArrived()
        }
        arrange("Add Photo", undo: undo) {
            $0.unused.removeAll { $0.id == photo.id }
            $0.photos.append(photo)
        }
        message = ""
    }

    /// Moves a photo to a place in the row, counted from 0. The first place makes it the main one.
    func move(_ photo: Photo, to place: Int, undo: UndoManager? = nil) {
        hasOwnOrder = true
        arrange("Move Photo", undo: undo) { fields in
            guard let from = fields.photos.firstIndex(where: { $0.id == photo.id }) else { return }
            let moved = fields.photos.remove(at: from)
            fields.photos.insert(moved, at: min(max(place, 0), fields.photos.count))
        }
    }

    private func arrange(_ name: String, undo: UndoManager?, _ change: (inout Fields) -> Void) {
        let before = PhotoSet(fields)
        change(&fields)
        guard PhotoSet(fields) != before else { return }
        hasArrangedPhotos = true
        if let undo { allowUndo(name, from: PhotoSet(fields), to: before, with: undo) }
    }

    /// Switches between the photo as it came and the one without its background.
    func toggleOriginal(_ photo: Photo, undo: UndoManager? = nil) {
        guard photo.cutout != nil else { return }
        arrange(photo.showsOriginal ? "Remove Background" : "Use Original Photo", undo: undo) { fields in
            if let index = fields.photos.firstIndex(where: { $0.id == photo.id }) { fields.photos[index].showsOriginal.toggle() }
        }
    }

    private struct PhotoSet: Equatable {
        var photos, unused: [Photo]
        init(_ fields: Fields) { (photos, unused) = (fields.photos, fields.unused) }
        func has(_ photo: Photo) -> Bool { photos.contains { $0.id == photo.id } || unused.contains { $0.id == photo.id } }
    }

    private func allowUndo(_ name: String, from after: PhotoSet, to before: PhotoSet, with undo: UndoManager) {
        if !undoManagers.contains(where: { $0 === undo }) { undoManagers.append(undo) }
        undo.registerUndo(withTarget: self) { draft in
            MainActor.assumeIsolated {
                guard !draft.isClosed else { return }
                let now = PhotoSet(draft.fields)
                // Photos that came from the shop's page in the meantime stay.
                let arrived = now.photos.filter { !before.has($0) && !after.has($0) }
                draft.fields.photos = before.photos + arrived
                draft.fields.unused = before.unused + now.unused.filter { !before.has($0) && !after.has($0) }
                draft.allowUndo(name, from: PhotoSet(draft.fields), to: now, with: undo)
            }
        }
        undo.setActionName(name)
    }

    // MARK: Reading a link

    /// Fills in the form from the shop's page, then from Maggie. Only blanks are filled, so nothing typed is lost.
    func startReading(with reader: ShopReader = .live) {
        guard isNew, reading == nil, let link = URL(string: fields.url).flatMap(WebFetcher.publicLink) else { return }
        if let saved = savedItem(with: fields.url) { return show(saved) }
        waiting = [.name, .brand, .price, .type, .details, .photos]
        reading = Task { await read(link, with: reader) }
    }

    func finishReading() async { await reading?.value }

    private func read(_ link: URL, with reader: ShopReader) async {
        let product = await reader.product(at: link)
        guard !isClosed else { return }
        // A short link can lead to something already saved.
        if let saved = savedItem(with: product.link.absoluteString) { return show(saved) }

        if !product.isForeign { fill(.name, \.name, product.details.name) }
        fill(.brand, \.brand, product.details.brand)
        if let price = product.price, fields.price == nil, !isEditingPrice {
            fields.price = price
            filledPrice = (price, false)
        }
        waiting.remove(.price)

        async let answer = reader.fillIn(product)
        for url in product.details.imageURLs.prefix(PhotoFetcher.maximumPhotos) {
            guard let data = await reader.image(url), !isClosed else { continue }
            let files = files
            guard let name = try? await Task.detached(operation: { try files.save(data, minimumSide: 150) }).value else { continue }
            guard !isClosed else {
                files.delete(name)
                break
            }
            newFiles.insert(name)
            fields.photos.append(Photo(file: name, source: url.absoluteString))
        }
        await sortPhotos(of: product, with: reader)
        waiting.remove(.photos)

        let result = await answer
        guard !isClosed else { return }
        if case .success(let found) = result {
            fill(.name, \.name, found.name)
            fill(.brand, \.brand, found.brand)
            fill(.details, \.details, found.details)
            if fields.category.isEmpty, fields.type.isEmpty {
                fields.category = found.category ?? ""
                fields.type = found.type ?? ""
            }
            if fields.buyIn == .anywhere { fields.buyIn = found.buyIn ?? .anywhere }
        }
        // The shop's own name is better than none, if Maggie couldn't translate it.
        fill(.name, \.name, product.details.name)
        waiting = []
        if fields.name.isEmpty {
            isUnread = true
            message = "This shop’s page couldn’t be read. The link is kept, so just add a name."
        } else if case .failure(let problem) = result {
            message = problem.message
        }
    }

    /// Keeps the photos the item needs, see PhotoChooser. An order Vivian has made in the meantime stays as it is.
    private func sortPhotos(of product: ShopReader.Product, with reader: ShopReader) async {
        let shop = fields.photos.filter { !$0.isUploaded }
        let own = fields.photos.filter(\.isUploaded)
        guard !shop.isEmpty, !hasOwnOrder else { return }
        let details = Maggie.Product(name: product.details.name ?? fields.name, brand: product.details.brand ?? fields.brand, link: product.link)
        let choice = await PhotoChooser(files: files, choose: reader.choose).pick(from: shop.map(\.file), own: own.map(\.file), of: details).choice
        guard !isClosed, !hasOwnOrder else { return }
        // Photos may have been added while Maggie was choosing. Nothing goes in front of the main one.
        let added = fields.photos.filter(\.isUploaded)
        let isOwnFirst = fields.photos.first?.isUploaded == true
        let sorted = shop.enumerated().map { index, photo in
            var photo = photo
            photo.hasBadge = choice.badges.contains(index)
            return photo
        }
        let kept = choice.keep.map { sorted[$0] }
        fields.photos = isOwnFirst ? added + kept : kept + added
        fields.unused = sorted.indices.filter { !choice.keep.contains($0) }.map { sorted[$0] }
    }

    private func fill(_ part: Waiting, _ field: WritableKeyPath<Fields, String>, _ value: String?) {
        guard waiting.contains(part), fields[keyPath: field].isEmpty, let value else { return }
        fields[keyPath: field] = value
        waiting.remove(part)
    }

    private func savedItem(with link: String) -> Item? {
        guard let key = WebLink.sameProductKey(link) else { return nil }
        let items = (try? context?.fetch(FetchDescriptor<Item>(sortBy: [SortDescriptor(\.position)]))) ?? []
        return items.first { $0.url.flatMap(WebLink.sameProductKey) == key }
    }

    /// Shows what's already saved. The shop's page and Claude aren't needed for it.
    private func show(_ saved: Item) {
        let (notes, recommendedBy) = (fields.notes, fields.recommendedBy)
        fields = Self.fields(of: saved)
        // A second copy starts with the photos in use.
        fields.unused = []
        original = fields
        if !notes.isEmpty { fields.notes = notes }
        if !recommendedBy.isEmpty { fields.recommendedBy = recommendedBy }
        filledPrice = (fields.price, saved.price?.isEnteredByHand ?? true)
        duplicate = saved
        waiting = []
        message = "You already saved this."
    }

    // MARK: Finishing

    /// Returns false, with a message, when something needs fixing first.
    func save() -> Bool {
        guard keepPrice() else { return false }
        func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

        let name = trimmed(fields.name)
        let category = trimmed(fields.category)
        guard !name.isEmpty else { return fail("The item needs a name.") }
        let url = trimmed(fields.url).isEmpty ? nil : WebLink.tidy(fields.url)
        guard url != nil || trimmed(fields.url).isEmpty else { return fail("The link isn’t a web address.") }
        let recommendedByURL = trimmed(fields.recommendedByURL).isEmpty ? nil : WebLink.tidy(fields.recommendedByURL)
        guard recommendedByURL != nil || trimmed(fields.recommendedByURL).isEmpty else {
            return fail("The link to the post isn’t a web address.")
        }

        guard let context else { return fail("Couldn’t save. The item is no longer in your collection.") }
        var newPhotos: [Photo] = []
        do {
            // Saving a second copy of an item gives it photo files of its own.
            newPhotos = try (fields.photos + fields.unused).filter { isNew || newFiles.contains($0.file) }.map { photo in
                guard !newFiles.contains(photo.file) else { return photo }
                var copy = Photo(file: try files.copy(photo.file), source: photo.source, isUploaded: photo.isUploaded)
                copy.hasBadge = photo.hasBadge
                newFiles.insert(copy.file)
                fields.photos = fields.photos.map { $0 == photo ? copy : $0 }
                return copy
            }
        } catch {
            return fail("Couldn’t save the photos. \(error.localizedDescription)")
        }
        let item: Item
        if let existing = self.item {
            item = existing
        } else {
            // New items go first.
            let first = try? context.fetch(FetchDescriptor<Item>(sortBy: [SortDescriptor(\.position)])).first
            item = Item(position: (first?.position ?? 1) - 1, name: name, category: category, dateAdded: .now)
            context.insert(item)
        }

        item.name = name
        item.brand = trimmed(fields.brand)
        item.buyIn = fields.buyIn
        item.category = category
        item.type = trimmed(fields.type)
        item.url = url
        item.recommendedBy = trimmed(fields.recommendedBy)
        item.recommendedByURL = recommendedByURL
        if isNew, recommendedByURL == nil, let link = Self.link(in: item.recommendedBy) {
            // The new item form has one field for either.
            (item.recommendedBy, item.recommendedByURL) = ("", link)
        }
        item.details = trimmed(fields.details)
        item.notes = trimmed(fields.notes)
        savePrice(of: item, in: context)
        let removed = savePhotos(of: item, adding: newPhotos, in: context)

        do {
            try context.save()
        } catch {
            context.rollback()
            return fail("Couldn’t save. \(error.localizedDescription)")
        }
        original = fields
        // Files go only once the change is safely stored.
        fields.unused.map(\.file).forEach(files.deleteOriginal)
        let kept = Set((fields.photos + fields.unused).map(\.file))
        removed.union(newFiles.subtracting(kept)).forEach(files.delete)
        newFiles = []
        close()
        self.item = item
        return true
    }

    /// Throws away the changes, and any image added along the way.
    func discard() {
        close()
        newFiles.forEach(files.delete)
        newFiles = []
    }

    /// Stops reading. Anything that arrives later is dropped.
    private func close() {
        isClosed = true
        reading?.cancel()
        waiting = []
        undoManagers.forEach { $0.removeAllActions(withTarget: self) }
    }

    /// "https://…" or "instagram.com/p/…", but not "Maya" or "mum".
    private static func link(in text: String) -> String? {
        guard !text.contains(" "), text.contains("://") || text.contains(/^[^\/]+\.[a-z]{2,}\//.ignoresCase()) else { return nil }
        return WebLink.tidy(text)
    }

    private func fail(_ text: String) -> Bool {
        message = text
        return false
    }

    private func savePrice(of item: Item, in context: ModelContext) {
        if isNew {
            let isByHand = fields.price != filledPrice.price || filledPrice.isByHand
            item.price = fields.price.map { Price($0, isEnteredByHand: isByHand) }
            return
        }
        guard fields.price != original.price else { return }
        if let old = item.price { context.delete(old) }
        item.price = fields.price.map { Price($0, isEnteredByHand: true) }
    }

    private func savePhotos(of item: Item, adding newPhotos: [Photo], in context: ModelContext) -> Set<String> {
        guard isNew || PhotoSet(fields) != PhotoSet(original) else { return [] }
        let all = fields.photos + fields.unused
        let kept = Set(all.map(\.file))
        // A second copy leaves the first one's photos alone.
        let removed = isNew ? [] : Set((original.photos + original.unused).map(\.file)).subtracting(kept)
        var gone = removed
        for image in item.images where removed.contains(image.originalFile) {
            if let cutout = image.cutoutFile { gone.insert(cutout) }
            item.images.removeAll { $0 === image }
            context.delete(image)
        }
        for photo in newPhotos {
            item.images.append(ItemImage(originalFile: photo.file, sourceURL: photo.source, order: item.images.count,
                                         isUploaded: photo.isUploaded, hasBadge: photo.hasBadge))
        }
        let places = Dictionary(all.enumerated().map { ($1.file, $0) }, uniquingKeysWith: { first, _ in first })
        let unused = Set(fields.unused.map(\.file))
        for image in item.images {
            image.order = places[image.originalFile] ?? image.order
            image.isUnused = unused.contains(image.originalFile)
            if image.isUnused, let cutout = image.cutoutFile {
                gone.insert(cutout)
                (image.cutoutFile, image.cutoutChecked, image.showsOriginal) = (nil, false, false)
            }
            let showsOriginal = fields.photos.first { $0.file == image.originalFile }?.showsOriginal ?? false
            // Looked at again, because the other picture has another shape.
            if image.showsOriginal != showsOriginal { (image.showsOriginal, image.shape, image.tileFit) = (showsOriginal, nil, nil) }
        }
        item.imageChosen = !isNew || hasArrangedPhotos || fields.photos.contains(where: \.isUploaded)
        return gone
    }
}
