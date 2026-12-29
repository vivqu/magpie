import Foundation
import MagpieCore
import SwiftData

/// Fills in photos for the imported items from their shop pages, slowly and only once for each item.
/// It takes nothing else from the page: names, prices and currencies stay as they are in the file.
@MainActor
struct PhotoFetcher {
    nonisolated static let maximumPhotos = 6

    let context: ModelContext
    var files = ImageFiles.shared
    var pause = Duration.seconds(1)
    var pauseForSameShop = Duration.seconds(5)
    var page: @Sendable (URL) async -> WebFetcher.Page
    var image: @Sendable (URL) async -> Data?
    var choose: ShopReader.Choose = ShopReader.live.choose

    init(context: ModelContext) {
        self.context = context
        let web = WebFetcher()
        page = { await web.page($0) }
        image = { await web.image($0) }
    }

    func run() async throws {
        let waiting = try context.fetch(FetchDescriptor<Item>(
            predicate: #Predicate { $0.catalogID != nil && $0.url != nil && $0.photosTried == nil },
            sortBy: [SortDescriptor(\.position)]))
        var lastVisit: [String: ContinuousClock.Instant] = [:]

        for item in waiting {
            guard needsPhotos(item), let url = item.url.flatMap({ URL(string: $0) }), let host = url.host() else { continue }
            if let last = lastVisit[host] { try await Task.sleep(until: last + pauseForSameShop) }
            let page = await page(url)
            lastVisit[host] = .now
            try await Task.sleep(for: pause)
            // Not reached, or the shop is busy: try again the next time the app opens.
            guard let status = page.status, status != 429, status < 500 else { continue }

            var saved: [(name: String, source: URL)] = []
            for link in await Self.photoLinks(in: page, url: url) {
                if let data = await image(link), let name = try await Self.save(data, in: files) {
                    saved.append((name, link))
                }
                try await Task.sleep(for: pause)
            }

            let product = Maggie.Product(name: item.name, brand: item.brand, link: url)
            let choice = await PhotoChooser(files: files, choose: choose).pick(from: saved.map(\.name), of: product).choice

            // Only the photos that are kept.
            let kept = choice.keep.map { saved[$0].name }
            let converted = await Task.detached { files.convert(kept) }.value

            // The user may have added an image or deleted the item in the meantime.
            guard needsPhotos(item) else {
                (saved.map(\.name) + converted.values).forEach(files.delete)
                continue
            }
            for (place, order) in choice.keep.enumerated() {
                item.images.append(ItemImage(originalFile: converted[saved[order].name] ?? saved[order].name, sourceURL: saved[order].source.absoluteString, order: place,
                                             hasBadge: choice.badges.contains(order)))
            }
            item.photosTried = .now
            try context.save()
            for (order, photo) in saved.enumerated() where !choice.keep.contains(order) || converted[photo.name] != nil { files.delete(photo.name) }
        }
    }

    private func needsPhotos(_ item: Item) -> Bool {
        !item.isDeleted && item.modelContext != nil && item.images.isEmpty && !item.imageChosen
    }

    @concurrent private static func photoLinks(in page: WebFetcher.Page, url: URL) async -> [URL] {
        guard page.isOK else { return [] }
        let base = page.finalURL.flatMap { URL(string: $0) } ?? url
        return Array(ProductPage.read(html: page.html, url: base).imageURLs.prefix(maximumPhotos))
    }

    @concurrent private static func save(_ data: Data, in files: ImageFiles) async throws -> String? {
        // Anything smaller is an icon or a tracking dot.
        try files.save(data, minimumSide: 150)
    }
}
