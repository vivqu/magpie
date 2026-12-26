import Foundation
import MagpieCore

// Tries every link in the catalog once and writes a short summary of what the pages publish about the product.
//
//   swift run link-check <catalog.csv> <results.md> <folder for saved pages>
//
// A page that's already in the folder is read from there, so a parser change can be checked without asking the shop again.

struct Page: Codable {
    var status: Int?
    var finalURL: String?
    var error: String?
    var html = ""
}

struct Outcome {
    let item: CatalogItem
    let url: URL
    let page: Page
    let sources: [(source: ProductPage.Source, details: ProductDetails)]
    let details: ProductDetails

    var shop: String { (url.host() ?? "").replacing(/^www\./, with: "") }

    var problem: String? {
        if let error = page.error { return error }
        if let status = page.status, !(200..<300).contains(status) { return "HTTP \(status)" }
        if details.isEmpty { return "Page loaded, but with no product data" }
        return nil
    }
}

let arguments = CommandLine.arguments
guard arguments.count == 4 else {
    print("Usage: link-check <catalog.csv> <results.md> <folder for saved pages>")
    exit(1)
}
let folder = URL(filePath: arguments[3])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

let configuration = URLSessionConfiguration.ephemeral
configuration.timeoutIntervalForRequest = 20
configuration.timeoutIntervalForResource = 45
configuration.httpAdditionalHeaders = [
    "User-Agent": "Mozilla/5.0 (compatible; ProductPageReader/1.0)",
    "Accept": "text/html,application/xhtml+xml",
    "Accept-Language": "en",
]
let session = URLSession(configuration: configuration)

func fetch(_ url: URL) async -> Page {
    do {
        let (data, response) = try await session.data(from: url)
        return Page(status: (response as? HTTPURLResponse)?.statusCode, finalURL: response.url?.absoluteString,
                    html: String(decoding: data.prefix(10_000_000), as: UTF8.self))
    } catch {
        return Page(error: (error as? URLError)?.localizedDescription ?? "Request failed")
    }
}

let catalog = Catalog.parse(try String(contentsOf: URL(filePath: arguments[1]), encoding: .utf8))
let links = catalog.items.compactMap { item in item.url.flatMap { URL(string: $0) }.map { (item, $0) } }
var lastVisit: [String: ContinuousClock.Instant] = [:]
var outcomes: [Outcome] = []

for (item, url) in links {
    let file = folder.appending(path: "\(item.id).json")
    let page: Page
    if let saved = try? JSONDecoder().decode(Page.self, from: Data(contentsOf: file)) {
        page = saved
    } else {
        // One at a time, and at least five seconds between visits to the same shop.
        let host = url.host() ?? ""
        if let last = lastVisit[host] { try await Task.sleep(until: last + .seconds(5)) }
        page = await fetch(url)
        lastVisit[host] = .now
        try JSONEncoder().encode(page).write(to: file)
        try await Task.sleep(for: .milliseconds(500))
    }
    let finalURL = page.finalURL.flatMap { URL(string: $0) } ?? url
    let ok = page.status.map { (200..<300).contains($0) } ?? false
    let outcome = Outcome(
        item: item, url: url, page: page,
        sources: ok ? ProductPage.readBySource(html: page.html, url: finalURL) : [],
        details: ok ? ProductPage.read(html: page.html, url: finalURL) : ProductDetails())
    outcomes.append(outcome)
    print("\(item.id) \(outcome.shop): \(outcome.problem ?? "ok") | \(outcome.details.name ?? "-") | "
        + "\(outcome.details.price.map { "\($0)" } ?? "-") \(outcome.details.currency ?? "-") | \(outcome.details.imageURLs.count) images")
}

// MARK: Summary

@MainActor func count(_ test: (Outcome) -> Bool) -> Int { outcomes.count(where: test) }
func isComplete(_ details: ProductDetails) -> Bool {
    details.name != nil && details.price != nil && details.currency != nil && !details.imageURLs.isEmpty
}
let total = outcomes.count
let today = Date.now.formatted(.iso8601.year().month().day())

var report = """
# Link test

Tried all \(total) links in `catalog.csv` once on \(today), with one plain request each, and read only the product data the page publishes for machines. No browser, no Maggie.

| Found | Links |
|---|---|
| Name | \(count { $0.details.name != nil }) of \(total) |
| Price | \(count { $0.details.price != nil }) of \(total) |
| Currency | \(count { $0.details.currency != nil }) of \(total) |
| Image | \(count { !$0.details.imageURLs.isEmpty }) of \(total) |
| All four | \(count { isComplete($0.details) }) of \(total) |
| Nothing | \(count { $0.details.isEmpty }) of \(total) |

## Where it came from

| Source | Pages that had it | Gave all four by itself |
|---|---|---|

"""
for source in ProductPage.Source.allCases {
    let found = outcomes.flatMap(\.sources).filter { $0.source == source }
    report += "| \(source.rawValue) | \(found.count) | \(found.count { isComplete($0.details) }) |\n"
}

report += "\n## Links that gave nothing\n\n| Item | Shop | What happened |\n|---|---|---|\n"
for outcome in outcomes where outcome.details.isEmpty {
    report += "| \(outcome.item.id) | \(outcome.shop) | \(outcome.problem ?? "") |\n"
}

report += "\n## Links missing something\n\n| Item | Shop | Missing |\n|---|---|---|\n"
for outcome in outcomes where !outcome.details.isEmpty && !isComplete(outcome.details) {
    let missing = [
        outcome.details.name == nil ? "name" : nil, outcome.details.price == nil ? "price" : nil,
        outcome.details.currency == nil ? "currency" : nil, outcome.details.imageURLs.isEmpty ? "image" : nil,
    ].compactMap { $0 }.joined(separator: ", ")
    report += "| \(outcome.item.id) | \(outcome.shop) | \(missing) |\n"
}

try report.write(to: URL(filePath: arguments[2]), atomically: true, encoding: .utf8)
print("Wrote \(arguments[2])")
