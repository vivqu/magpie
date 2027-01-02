import Foundation
import MagpieCore
import SwiftData

/// The form's working copy, for an item being edited or a new one. Nothing reaches the collection until Save.
@MainActor @Observable
final class ItemDraft: Identifiable {
    struct Photo: Equatable, Identifiable {
        var file: String
        /// Where it came from, for a photo from the shop's page.
        var source: String?
        var isUploaded = false
        var hasBadge = false
        /// Made by OpenAI from the other photos.
        var isCover = false
        /// The photo without its background, when there is one.
        var cutout: String?
        var showsOriginal = false
        /// What it was before its background was removed with the sparkle. At most one, kept as long as the photo is.
        var earlier: [Photo] = []
        var id: String { file }
        /// Taken by the user, not by the shop, whatever has been done to it since.
        var isOwn: Bool { (earlier.first ?? self).isUploaded && !isCover }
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
        var isOwned = false
        var size = ""
        var fit = ""
        /// Midnight UTC, see BoughtDay.
        var dateBought: Date?
        /// The first one is the main photo everywhere.
        var photos: [Photo]
        /// Photos from a new item's shop that Maggie left out. Any of them can be added until it's saved, and then they're deleted.
        var unused: [Photo] = []
        var related: [Item] = []
    }

    /// A photo from the first add page.
    struct NewPhoto {
        let data: Data
        /// The photo with its background, when that was removed there.
        var original: Data?
    }

    /// What the form is still waiting for while a page is read.
    enum Waiting: Hashable { case name, brand, buyIn, price, type, details, photos }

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
    var categoryFile = CategoryFile()
    /// Files made for this form, uploaded or from the page. They go again unless they're saved.
    private var newFiles: Set<String> = []
    /// The price as it was filled in, and whether the user gave it.
    private var filledPrice: (price: PriceDetails?, isByHand: Bool) = (nil, true)
    /// Where Maggie says the brand is from, or else where the page says it's sold, for a brand that isn't in the collection yet.
    private var foundPlace: BuyIn?
    /// True once the user has chosen where to buy it, so nothing else changes it.
    private var hasPickedPlace = false
    private var reading: Task<Void, Never>?
    /// The photos an owned item had when its product page was pasted in. Nil for any other page. They all stay, in front.
    private var photosBefore: Set<String>?
    /// What a pasted product page filled in, in words.
    private(set) var foundOnPage = ""
    private var isClosed = false
    /// True once it's been saved on the other tab, Saved or Collection, than it was on.
    private(set) var hasMoved = false
    /// True once the user has added, moved or removed a photo.
    private var hasArrangedPhotos = false
    /// True once the user has moved or removed one, so the order is theirs.
    private var hasOwnOrder = false
    /// True when the user's photos came along with the link. They go after the shop's.
    private var ownPhotosGoLast = false
    private var undoManagers: [UndoManager] = []
    /// Photos whose background is being removed.
    private var cleaning: [String: Task<String?, Never>] = [:]
    private var creatingCover: Task<String?, Never>?
    /// Why OpenAI's last try at a photo changed nothing, by photo, until the next try.
    private(set) var photoProblems: [String: PhotoCleaner.Problem] = [:]
    private(set) var coverProblem: PhotoCleaner.Problem?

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
        let fields = Self.fields(of: item, files: files)
        self.fields = fields
        original = fields
    }

    /// A new item, from a link or a photo.
    init(newIn context: ModelContext, link: String = "", isOwned: Bool = false, files: ImageFiles = .shared) {
        isNew = true
        self.context = context
        self.files = files
        let fields = Fields(name: "", brand: "", buyIn: .anywhere, category: "", type: "", url: link, recommendedBy: "",
                        recommendedByURL: "", details: "", notes: "", isOwned: isOwned, photos: [])
        self.fields = fields
        original = fields
    }

    private static func fields(of item: Item, files: ImageFiles) -> Fields {
        func photo(_ image: ItemImage) -> Photo {
            let kept = image.keptFile.flatMap { files.exists($0) ? Photo(file: $0, source: image.keptSourceURL, isUploaded: image.keptIsUploaded, hasBadge: image.hasBadge) : nil }
            return Photo(file: image.originalFile, source: image.sourceURL, isUploaded: image.isUploaded, hasBadge: image.hasBadge, isCover: image.isGenerated && kept == nil,
                  cutout: image.cutoutFile, showsOriginal: image.showsOriginal, earlier: kept.map { [$0] } ?? [])
        }
        return Fields(
            name: item.name, brand: item.brand, buyIn: item.buyIn, price: item.price?.details, category: item.category,
            type: item.type, url: item.url ?? "", recommendedBy: item.recommendedBy,
            recommendedByURL: item.recommendedByURL ?? "", details: item.details, notes: item.notes,
            isOwned: item.isOwned, size: item.size, fit: item.fit, dateBought: item.dateBought,
            photos: item.orderedImages.map(photo), related: item.related)
    }

    var isReading: Bool { !waiting.isEmpty }
    var canSave: Bool { !isReading && progress == nil && (!isNew || !fields.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }

    var hasChanges: Bool { fields != original || !cleaning.isEmpty || creatingCover != nil || (isEditingPrice && typedPrice != .some(fields.price)) }

    // MARK: Collection

    /// True while the price is the one that was already there.
    var hasSavedPrice: Bool { fields.price != nil && fields.price == original.price }

    /// Saves the item as owned, or as only wanted again. Its size, fit and date stay either way.
    /// Returns false, with a message, when something needs fixing first.
    func move(toCollection isOwned: Bool) -> Bool {
        let before = fields.isOwned
        fields.isOwned = isOwned
        if save() { return true }
        fields.isOwned = before
        return false
    }

    /// Adds photos in front of the others, in the order given.
    func addFirst(_ images: [Data]) async {
        let before = Set(fields.photos.map(\.id))
        await add(images)
        for (place, photo) in fields.photos.filter({ !before.contains($0.id) }).enumerated() { move(photo, to: place) }
    }

    /// Adds the user's photos after the ones they already have, and in front of the shop's. Returns the last one.
    func addOwn(_ images: [Data]) async -> String? {
        let before = Set(fields.photos.map(\.id))
        let first = (fields.photos.lastIndex(where: \.isOwn) ?? -1) + 1
        await add(images)
        let added = fields.photos.filter { !before.contains($0.id) }
        for (place, photo) in added.enumerated() { move(photo, to: first + place) }
        return added.last?.file
    }

    // MARK: Buy in

    func pickPlace(_ place: BuyIn) {
        hasPickedPlace = true
        fields.buyIn = place
    }

    /// Fills in where to buy a new item, from the newest saved item of the same brand. When that has no place, or there is
    /// none, it's what Maggie found. A place the user picked stays. Where something owned was bought is theirs to say.
    func fillPlace() {
        guard isNew, !fields.isOwned, !isClosed, duplicate == nil, !hasPickedPlace else { return }
        let saved = savedPlace(of: fields.brand)
        fields.buyIn = saved == .anywhere ? foundPlace ?? .anywhere : saved
    }

    private func savedPlace(of brand: String) -> BuyIn {
        func key(_ brand: String) -> String {
            brand.trimmingCharacters(in: .whitespacesAndNewlines).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        }
        let brand = key(brand)
        guard !brand.isEmpty else { return .anywhere }
        // New items go first, so the first match is the newest.
        let items = (try? context?.fetch(FetchDescriptor<Item>(sortBy: [SortDescriptor(\.position)]))) ?? []
        return items.first { key($0.brand) == brand }?.buyIn ?? .anywhere
    }

    // MARK: Related items

    /// Links an item, or takes the link away again. They stay in the collection's order, so on and off again is no change.
    func toggleRelated(_ item: Item) {
        if fields.related.contains(where: { $0.isSame(as: item) }) {
            fields.related.removeAll { $0.isSame(as: item) }
        } else {
            fields.related = (fields.related + [item]).sorted { $0.position < $1.position }
        }
    }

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
    func add(_ images: [Data], undo: UndoManager? = nil) async -> String? { await add(images.map { NewPhoto(data: $0) }, undo: undo) }

    @discardableResult
    func add(_ images: [NewPhoto], undo: UndoManager? = nil) async -> String? {
        let files = files
        let names = await Task.detached {
            images.map { image in (try? files.save(image.data)).map { (file: $0, original: image.original.flatMap { try? files.save($0) }) } }
        }.value
        let saved = names.compactMap { $0 }
        let made = saved.flatMap { [$0.file, $0.original].compactMap { $0 } }
        guard !isClosed else {
            made.forEach(files.delete)
            return nil
        }
        newFiles.formUnion(made)
        arrange(saved.count == 1 ? "Add Photo" : "Add Photos", undo: undo) { fields in
            fields.photos += saved.map { Photo(file: $0.file, isUploaded: true, earlier: $0.original.map { [Photo(file: $0, isUploaded: true)] } ?? []) }
        }
        message = Self.unreadMessage(names.count - saved.count, of: names.count)
        return saved.last?.file
    }

    static func unreadMessage(_ unread: Int, of count: Int) -> String {
        switch unread {
        case 0: ""
        case 1: count == 1 ? "That file isn’t an image Magpie can read." : "One of those files isn’t an image Magpie can read."
        default: "\(unread) of those files aren’t images Magpie can read."
        }
    }

    /// Deletes a photo and its web address once the item is saved. Until then it can be undone.
    func remove(_ photo: Photo, undo: UndoManager? = nil) {
        hasOwnOrder = true
        stopRemovingBackground(of: photo)
        arrange("Remove Photo", undo: undo) { $0.photos.removeAll { $0.id == photo.id } }
    }

    /// Puts a photo Maggie left out at the end of the row.
    func use(_ photo: Photo, undo: UndoManager? = nil) {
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

    // MARK: Backgrounds

    func isRemovingBackground(of photo: Photo) -> Bool { cleaning[photo.id] != nil }

    /// Sends one photo to OpenAI, and puts what comes back in its place. The photo as it was is kept.
    /// The task gives the new file, or nil when the photo stays as it is.
    @discardableResult
    func removeBackground(of photo: Photo, undo: UndoManager? = nil, with cleaner: PhotoCleaner = .live) -> Task<String?, Never>? {
        guard !isClosed, cleaning[photo.id] == nil else { return nil }
        message = ""
        photoProblems[photo.id] = nil
        let files = files
        let task = Task<String?, Never> {
            let data = await Task.detached { try? Data(contentsOf: files.original(photo.file)) }.value
            guard !Task.isCancelled else { return nil }
            let result = if let data { await cleaner.clean(data) } else { Result<Data, PhotoCleaner.Problem>.failure(.failed) }
            guard !Task.isCancelled else { return nil }
            var made: String?
            if case .success(let picture) = result { made = await Task.detached { try? files.save(picture) }.value }
            guard !Task.isCancelled, !isClosed else {
                made.map(files.delete)
                return nil
            }
            cleaning[photo.id] = nil
            guard let made else {
                let problem = PhotoCleaner.noted(result, for: "Remove background")
                (message, photoProblems[photo.id]) = (problem.message, problem)
                return nil
            }
            newFiles.insert(made)
            replace(photo, with: Photo(file: made, isUploaded: true, hasBadge: photo.hasBadge, earlier: [photo]), "Remove Background", undo: undo)
            return made
        }
        cleaning[photo.id] = task
        return task
    }

    func stopRemovingBackground(of photo: Photo) { cleaning.removeValue(forKey: photo.id)?.cancel() }

    /// Puts back the photo as it was before its background was removed. Returns its file.
    @discardableResult
    func bringBack(_ photo: Photo, undo: UndoManager? = nil) -> String? {
        guard let earlier = photo.earlier.first else { return nil }
        replace(photo, with: earlier, "Bring Back Original", undo: undo)
        return earlier.file
    }

    // MARK: Cover photo

    var isCreatingCover: Bool { creatingCover != nil }

    /// Sends OpenAI every photo of the item, the unused ones last, with its name, type and description as they are in the
    /// form right now. Nothing else goes along. Then puts the flat photo it makes in front of them.
    /// The task gives the new file, or nil when nothing changed.
    @discardableResult
    func createCover(undo: UndoManager? = nil, with cleaner: PhotoCleaner = .live) -> Task<String?, Never>? {
        let photos = (fields.photos + fields.unused).filter { !$0.isCover }.map(\.shown)
        guard !isClosed, creatingCover == nil, !photos.isEmpty else { return nil }
        message = ""
        coverProblem = nil
        let product = BackgroundRemover.Product(name: fields.name, type: fields.type, details: fields.details)
        let files = files
        let task = Task<String?, Never> {
            let data = await Task.detached { photos.compactMap { try? Data(contentsOf: files.original($0)) } }.value
            guard !Task.isCancelled else { return nil }
            let result = await cleaner.cover(data, product)
            guard !Task.isCancelled else { return nil }
            var made: String?
            if case .success(let picture) = result { made = await Task.detached { try? files.save(picture) }.value }
            guard !Task.isCancelled, !isClosed else {
                made.map(files.delete)
                return nil
            }
            creatingCover = nil
            guard let made else {
                let problem = PhotoCleaner.noted(result, for: "Create cover")
                (message, coverProblem) = (problem.coverMessage, problem)
                return nil
            }
            newFiles.insert(made)
            hasOwnOrder = true
            arrange("Create Cover", undo: undo) { $0.photos.insert(Photo(file: made, isUploaded: true, isCover: true), at: 0) }
            return made
        }
        creatingCover = task
        return task
    }

    func stopCreatingCover() {
        creatingCover?.cancel()
        creatingCover = nil
    }

    private func replace(_ photo: Photo, with new: Photo, _ name: String, undo: UndoManager?) {
        hasOwnOrder = true
        arrange(name, undo: undo) { fields in
            if let index = fields.photos.firstIndex(where: { $0.id == photo.id }) { fields.photos[index] = new }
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
    /// `photos` are the user's own, added along with the link. They're always kept, after the shop's.
    func startReading(with reader: ShopReader = .live, adding photos: [NewPhoto] = []) {
        guard isNew, reading == nil, let link = URL(string: fields.url).flatMap(WebFetcher.publicLink) else { return }
        if photos.isEmpty, let saved = savedItem(with: fields.url) { return show(saved) }
        waiting = [.name, .brand, .type, .details, .photos]
        if !fields.isOwned { waiting.formUnion([.buyIn, .price]) }
        ownPhotosGoLast = !photos.isEmpty
        reading = Task {
            if !photos.isEmpty {
                await add(photos)
                guard !isClosed else { return }
                if let saved = savedItem(with: fields.url) { return show(saved) }
            }
            await read(link, with: reader)
        }
    }

    func finishReading() async { await reading?.value }

    /// Reads a product page pasted into an owned item that had none. Like a new item's page, it only fills in what's empty.
    func readPastedPage(with reader: ShopReader = .live) {
        guard fields.isOwned, original.url.isEmpty, !isReading, !isClosed,
              let link = WebLink.tidy(fields.url).flatMap(URL.init(string:)).flatMap(WebFetcher.publicLink) else { return }
        let before = fields
        photosBefore = Set(fields.photos.map(\.id))
        (message, foundOnPage) = ("", "")
        waiting = [.photos]
        if fields.name.isEmpty { waiting.insert(.name) }
        if fields.brand.isEmpty { waiting.insert(.brand) }
        if fields.category.isEmpty, fields.type.isEmpty { waiting.insert(.type) }
        if fields.details.isEmpty { waiting.insert(.details) }
        reading = Task {
            await read(link, with: reader)
            guard !isClosed else { return }
            foundOnPage = whatCame(since: before)
            if foundOnPage.isEmpty, message.isEmpty { message = "Nothing new was found on that page. The link is kept." }
        }
    }

    private func whatCame(since before: Fields) -> String {
        var parts: [String] = []
        if before.name.isEmpty, !fields.name.isEmpty { parts.append("name") }
        if before.brand.isEmpty, !fields.brand.isEmpty { parts.append("brand") }
        if before.category.isEmpty, before.type.isEmpty, !fields.category.isEmpty || !fields.type.isEmpty { parts.append("type") }
        if before.details.isEmpty, !fields.details.isEmpty { parts.append("description") }
        let photos = fields.photos.count { photo in !photo.isUploaded && !before.photos.contains { $0.id == photo.id } }
        if photos > 0 { parts.append("\(photos) shop photo\(photos == 1 ? "" : "s")") }
        guard !parts.isEmpty else { return "" }
        let list = parts.formatted(.list(type: .and).locale(Locale(identifier: "en_GB")))
        return list.prefix(1).uppercased() + list.dropFirst() + " came from this page"
    }

    private func read(_ link: URL, with reader: ShopReader) async {
        let product = await reader.product(at: link)
        guard !isClosed else { return }
        // A short link can lead to something already saved.
        if photosBefore == nil, let saved = savedItem(with: product.link.absoluteString) { return show(saved) }

        if !product.isForeign { fill(.name, \.name, product.details.name) }
        fill(.brand, \.brand, product.details.brand)
        // What was paid is the user's to say. Today's price in the shop could be another one.
        if let price = product.price, !fields.isOwned, fields.price == nil, !isEditingPrice {
            fields.price = price
            filledPrice = (price, false)
        }
        waiting.remove(.price)

        let list = categoryFile.read()
        let saved = (try? context?.fetch(FetchDescriptor<Item>(sortBy: [SortDescriptor(\.position)]))) ?? []
        // From the items, only the names of their categories.
        let categories = list.categories.adding(saved.map { Categories.Group(category: $0.category) })
        async let answer = reader.fillIn(product, categories: categories)
        let sources = Set(fields.photos.flatMap { [$0] + $0.earlier }.compactMap(\.source))
        for url in product.details.imageURLs.prefix(PhotoFetcher.maximumPhotos) where !sources.contains(url.absoluteString) {
            guard let data = await reader.image(url), !isClosed else { continue }
            let files = files
            guard let name = try? await Task.detached(operation: { try files.save(data, minimumSide: 150) }).value else { continue }
            guard !isClosed else {
                files.delete(name)
                break
            }
            newFiles.insert(name)
            let photo = Photo(file: name, source: url.absoluteString)
            let place = ownPhotosGoLast && !hasOwnOrder ? fields.photos.firstIndex(where: \.isUploaded) : nil
            fields.photos.insert(photo, at: place ?? fields.photos.count)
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
            foundPlace = found.place
        }
        fillPlace()
        // The shop's own name is better than none, if Maggie couldn't translate it.
        fill(.name, \.name, product.details.name)
        waiting = []
        if fields.name.isEmpty {
            isUnread = true
            message = "This shop’s page couldn’t be read. The link is kept, so just add a name."
        } else if photosBefore != nil, product.details.name == nil, result == nil {
            message = "This shop’s page couldn’t be read. The link is kept."
        } else if case .failure(let problem) = result {
            message = problem.message
        } else if list.isBroken, result != nil {
            message = CategoryFile.problem
        }
    }

    /// Keeps the photos the item needs, see PhotoChooser. An order the user has made in the meantime stays as it is.
    private func sortPhotos(of product: ShopReader.Product, with reader: ShopReader) async {
        // What an owned item already had is never sorted or left out.
        func isOld(_ photo: Photo) -> Bool { photo.isUploaded || photosBefore?.contains(photo.id) == true }
        let shop = fields.photos.filter { !isOld($0) }
        let own = fields.photos.filter(isOld)
        guard !shop.isEmpty, !hasOwnOrder else { return }
        let details = Maggie.Product(name: product.details.name ?? fields.name, brand: product.details.brand ?? fields.brand, link: product.link)
        let choice = await PhotoChooser(files: files, choose: reader.choose).pick(from: shop.map(\.file), own: own.map(\.file), of: details).choice
        guard !isClosed, !hasOwnOrder else { return }
        // Photos may have been added while Maggie was choosing. Nothing goes in front of the main one.
        let added = fields.photos.filter(isOld)
        let isOwnFirst = !ownPhotosGoLast && fields.photos.first.map(isOld) == true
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

    /// Shows what's already saved, under anything the user has filled in here. The shop's page and Claude aren't needed for it.
    private func show(_ saved: Item) {
        let (notes, recommendedBy, recommendedByURL) = (fields.notes, fields.recommendedBy, fields.recommendedByURL)
        let own = fields.photos.filter(\.isUploaded)
        let link = fields.url == original.url ? nil : fields.url
        let related = fields.related
        // Saved again, it goes where the user was adding it.
        let isOwned = fields.isOwned
        fields = Self.fields(of: saved, files: files)
        fields.isOwned = isOwned
        original = fields
        fields.photos += own
        if !notes.isEmpty { fields.notes = notes }
        if !recommendedBy.isEmpty { fields.recommendedBy = recommendedBy }
        if !recommendedByURL.isEmpty { fields.recommendedByURL = recommendedByURL }
        if let link { fields.url = link }
        for item in related where !fields.related.contains(where: { $0.isSame(as: item) }) { toggleRelated(item) }
        filledPrice = (fields.price, saved.price?.isEnteredByHand ?? true)
        duplicate = saved
        waiting = []
        message = "You already saved this."
    }

    // MARK: Finishing

    /// What the form is waiting for before it can be saved, while a photo is being made.
    var progress: String? {
        if isCreatingCover { return "Creating the cover. You can save when it’s done, or stop it with the ×." }
        return cleaning.isEmpty ? nil : "Removing the background. You can save when it’s done, or stop it with the ×."
    }

    static let stillRemoving = "Still removing a background. Wait for it to finish, or stop it with the ×."
    static let stillCreating = "Still creating the cover. Wait for it to finish, or stop it with the ×."

    /// Returns false, with a message, when something needs fixing first.
    func save() -> Bool {
        guard keepPrice() else { return false }
        guard cleaning.isEmpty else { return fail(Self.stillRemoving) }
        guard creatingCover == nil else { return fail(Self.stillCreating) }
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
        /// The originals of new cutouts, by the cutout's file.
        var originals: [String: String] = [:]
        do {
            // Saving a second copy of an item gives it photo files of its own. So does putting back an original.
            let saved = isNew ? [] : Set(original.photos.map(\.file))
            newPhotos = try fields.photos.filter { !saved.contains($0.file) }.map { photo in
                guard !newFiles.contains(photo.file) else { return photo }
                var copy = Photo(file: try files.copy(photo.file), source: photo.source, isUploaded: photo.isUploaded, isCover: photo.isCover, earlier: photo.earlier)
                copy.hasBadge = photo.hasBadge
                newFiles.insert(copy.file)
                fields.photos = fields.photos.map { $0 == photo ? copy : $0 }
                return copy
            }
            // Only the photos that are kept. What they were before goes with the ones left out.
            let converted = files.convert(newPhotos.map(\.file))
            newFiles.formUnion(converted.values)
            func smaller(_ photo: Photo) -> Photo {
                guard let file = converted[photo.file] else { return photo }
                var photo = photo
                photo.file = file
                return photo
            }
            newPhotos = newPhotos.map(smaller)
            fields.photos = fields.photos.map(smaller)
            for photo in newPhotos {
                guard let earlier = photo.earlier.first else { continue }
                let name = try files.copy(earlier.file, toOriginals: true)
                newFiles.insert(name)
                originals[photo.file] = name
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
        item.details = trimmed(fields.details)
        item.notes = trimmed(fields.notes)
        let hasMoved = !isNew && item.isOwned != fields.isOwned
        item.isOwned = fields.isOwned
        item.size = trimmed(fields.size)
        item.fit = trimmed(fields.fit)
        item.dateBought = fields.dateBought
        savePrice(of: item, in: context)
        // Only what changed here, so a link made in the meantime stays.
        let before = isNew ? [] : original.related
        fields.related.filter { new in !before.contains { $0.isSame(as: new) } }.forEach(item.relate)
        before.filter { old in !fields.related.contains { $0.isSame(as: old) } }.forEach(item.unrelate)
        let removed = savePhotos(of: item, adding: newPhotos, originals: originals, in: context)

        do {
            try context.save()
        } catch {
            context.rollback()
            return fail("Couldn’t save. \(error.localizedDescription)")
        }
        fields.unused = []
        original = fields
        // Files go only once the change is safely stored.
        let kept = Set(fields.photos.map(\.file)).union(originals.values)
        removed.union(newFiles.subtracting(kept)).forEach(files.delete)
        newFiles = []
        close()
        self.item = item
        self.hasMoved = hasMoved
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
        cleaning.values.forEach { $0.cancel() }
        cleaning = [:]
        (photoProblems, coverProblem) = ([:], nil)
        stopCreatingCover()
        undoManagers.forEach { $0.removeAllActions(withTarget: self) }
    }

    private func fail(_ text: String) -> Bool {
        message = text
        return false
    }

    private func savePrice(of item: Item, in context: ModelContext) {
        let isByHand = fields.price != filledPrice.price || filledPrice.isByHand
        if isNew {
            item.price = fields.price.map { Price($0, isEnteredByHand: isByHand) }
            return
        }
        guard fields.price != original.price else { return }
        if let old = item.price { context.delete(old) }
        item.price = fields.price.map { Price($0, isEnteredByHand: isByHand) }
    }

    private func savePhotos(of item: Item, adding newPhotos: [Photo], originals: [String: String], in context: ModelContext) -> Set<String> {
        guard isNew || PhotoSet(fields) != PhotoSet(original) else { return [] }
        let kept = Set(fields.photos.map(\.file))
        // A second copy leaves the first one's photos alone.
        let removed = isNew ? [] : Set(original.photos.map(\.file)).subtracting(kept)
        var gone = removed
        for image in item.images where removed.contains(image.originalFile) {
            gone.formUnion(image.allFiles)
            item.images.removeAll { $0 === image }
            context.delete(image)
        }
        for photo in newPhotos {
            let image = ItemImage(originalFile: photo.file, sourceURL: photo.source, order: item.images.count, isGenerated: photo.isCover || !photo.earlier.isEmpty,
                                  isUploaded: photo.isUploaded, hasBadge: photo.hasBadge)
            if let earlier = photo.earlier.first, let kept = originals[photo.file] {
                (image.keptFile, image.keptSourceURL, image.keptIsUploaded) = (kept, earlier.source, earlier.isUploaded)
            }
            item.images.append(image)
        }
        let places = Dictionary(fields.photos.enumerated().map { ($1.file, $0) }, uniquingKeysWith: { first, _ in first })
        for image in item.images {
            image.order = places[image.originalFile] ?? image.order
            let showsOriginal = fields.photos.first { $0.file == image.originalFile }?.showsOriginal ?? false
            // Looked at again, because the other picture has another shape.
            if image.showsOriginal != showsOriginal { (image.showsOriginal, image.shape, image.tileFit, image.nearColor) = (showsOriginal, nil, nil, nil) }
        }
        item.imageChosen = !isNew || hasArrangedPhotos || fields.photos.contains(where: \.isUploaded)
        return gone
    }
}
