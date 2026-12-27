import Foundation

/// One item from catalog.csv, checked and ready to store.
public struct CatalogItem: Equatable, Sendable {
    public var id: String
    public var name: String
    public var brand: String
    public var category: String
    public var type: String
    public var price: PriceDetails?
    /// True when Vivian gave the price.
    public var isPriceEnteredByHand: Bool
    public var url: String?
    /// The main photo's address first.
    public var imageURLs: [String]
    public var buyIn: BuyIn
    public var recommendedBy: String
    public var recommendedByURL: String?
    public var details: String
    public var notes: String
    /// yyyy-MM-dd, when the file has it.
    public var dayAdded: String?
    /// The ids of related items: the links Vivian made, the ones Maggie made, and the ones Vivian removed.
    public var related: [String] = []
    public var relatedByMaggie: [String] = []
    public var relatedRemoved: [String] = []

    public init(id: String, name: String, brand: String, category: String, type: String, price: PriceDetails?, isPriceEnteredByHand: Bool, url: String?,
                imageURLs: [String], buyIn: BuyIn, recommendedBy: String, recommendedByURL: String?, details: String, notes: String, dayAdded: String?) {
        (self.id, self.name, self.brand, self.category, self.type) = (id, name, brand, category, type)
        (self.price, self.isPriceEnteredByHand, self.url, self.imageURLs, self.buyIn) = (price, isPriceEnteredByHand, url, imageURLs, buyIn)
        (self.recommendedBy, self.recommendedByURL, self.details, self.notes, self.dayAdded) = (recommendedBy, recommendedByURL, details, notes, dayAdded)
    }
}

public struct CatalogFailure: Equatable, Sendable, CustomStringConvertible {
    public let line: Int
    public let id: String
    public let reason: String

    public var description: String {
        "Line \(line)\(id.isEmpty ? "" : " (\(id))"): \(reason)"
    }
}

public struct CatalogResult: Sendable {
    public var items: [CatalogItem] = []
    /// Rows that were left out, and why.
    public var failures: [CatalogFailure] = []
}

public enum Catalog {
    static let requiredColumns = [
        "id", "brand", "name", "category", "type", "price_usd", "original_price", "original_currency",
        "fx_rate_to_usd", "fx_date", "price_entered_by", "url", "image_url", "where_to_buy", "found_through",
        "found_through_url", "description", "notes", "date_added",
    ]

    struct Problem: Error { let reason: String }

    /// The columns of an export. An older file without the last ones can still be read.
    static let columns = [
        "id", "brand", "name", "category", "type", "price_usd", "original_price", "original_currency", "fx_rate_to_usd", "fx_date", "price_entered_by",
        "url", "image_url", "more_image_urls", "where_to_buy", "found_through", "found_through_url", "description", "notes", "date_added",
        "related_items", "related_items_by_maggie", "removed_related_items",
    ]

    /// Everything about the items that fits in a table. It reads back the same.
    public static func text(for items: [CatalogItem]) -> String {
        func number(_ value: Decimal?) -> String { value.map { "\($0)" } ?? "" }
        return CSV.write([columns] + items.map { item in
            let buyIn = switch item.buyIn {
            case .anywhere: ""
            case .uk: "UK brand"
            case .europe: "European brand"
            case .usa: "US only"
            case .china: "Chinese brand"
            case .korea: "Korean brand"
            }
            return [
                item.id, safe(item.brand), safe(item.name), safe(item.category), safe(item.type),
                number(item.price?.usd), number(item.price?.originalAmount), item.price?.originalCurrency ?? "", number(item.price?.exchangeRate),
                item.price?.rateDay ?? "", item.isPriceEnteredByHand ? "Vivian" : "",
                item.url ?? "", item.imageURLs.first ?? "", item.imageURLs.dropFirst().joined(separator: " "), buyIn,
                safe(item.recommendedBy), item.recommendedByURL ?? "", safe(item.details), safe(item.notes), item.dayAdded ?? "",
                item.related.joined(separator: " "), item.relatedByMaggie.joined(separator: " "), item.relatedRemoved.joined(separator: " "),
            ]
        })
    }

    /// A spreadsheet runs text that starts like a formula, and some of the text came from shops. An apostrophe in front stops that.
    private static func safe(_ text: String) -> String { startsLikeAFormula(text) ? "'" + text : text }

    private static func startsLikeAFormula(_ text: some StringProtocol) -> Bool {
        let rest = text.drop { $0 == "'" }
        return rest.first.map { "=+-@\t".contains($0) } ?? false
    }

    private static func unsafe(_ text: String) -> String { text.hasPrefix("'") && startsLikeAFormula(text) ? String(text.dropFirst()) : text }

    public static func parse(_ text: String) -> CatalogResult {
        var result = CatalogResult()
        let records = CSV.parse(text)
        guard let header = records.first else {
            result.failures.append(CatalogFailure(line: 1, id: "", reason: "The file is empty."))
            return result
        }
        let missing = requiredColumns.filter { !header.fields.contains($0) }
        guard missing.isEmpty else {
            result.failures.append(CatalogFailure(
                line: header.line, id: "", reason: "Missing columns: \(missing.joined(separator: ", "))."))
            return result
        }

        var seen: Set<String> = []
        for record in records.dropFirst() {
            let row = Dictionary(zip(header.fields, record.fields.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }),
                                 uniquingKeysWith: { first, _ in first })
            let id = row["id"] ?? ""
            do {
                guard record.fields.count == header.fields.count else {
                    throw Problem(reason: "Has \(record.fields.count) columns instead of \(header.fields.count).")
                }
                let item = try item(from: row)
                guard seen.insert(item.id).inserted else { throw Problem(reason: "This id is used twice.") }
                result.items.append(item)
            } catch {
                let reason = (error as? Problem)?.reason ?? error.localizedDescription
                result.failures.append(CatalogFailure(line: record.line, id: id, reason: reason))
            }
        }
        return result
    }

    private static func item(from row: [String: String]) throws -> CatalogItem {
        func text(_ column: String) -> String { unsafe(row[column] ?? "") }
        func ids(_ column: String) -> [String] { text(column).split(separator: " ").map(String.init) }
        func required(_ column: String) throws -> String {
            guard !text(column).isEmpty else { throw Problem(reason: "No \(column).") }
            return text(column)
        }
        func link(_ column: String) throws -> String? {
            guard !text(column).isEmpty else { return nil }
            guard let url = URL(string: text(column)), ["http", "https"].contains(url.scheme?.lowercased()), url.host() != nil
            else { throw Problem(reason: "\(column) isn't a web link.") }
            return text(column)
        }
        /// Addresses are separated by spaces, which they can't contain themselves.
        func links(_ column: String) throws -> [String] {
            try text(column).split(separator: " ").map { address in
                guard let url = URL(string: String(address)), ["http", "https"].contains(url.scheme?.lowercased()), url.host() != nil
                else { throw Problem(reason: "\(column) isn't a web link.") }
                return String(address)
            }
        }
        func day(_ column: String) throws -> String? {
            guard !text(column).isEmpty else { return nil }
            guard text(column).wholeMatch(of: /\d{4}-\d{2}-\d{2}/) != nil,
                  (try? Date(text(column), strategy: .iso8601.year().month().day())) != nil
            else { throw Problem(reason: "\(column) isn't a yyyy-mm-dd date.") }
            return text(column)
        }

        let buyIn: BuyIn = switch text("where_to_buy").lowercased() {
        case "": .anywhere
        case "uk brand": .uk
        case "european brand": .europe
        case "us only": .usa
        case "chinese brand": .china
        case "korean brand": .korea
        default: throw Problem(reason: "Unknown where_to_buy: \(text("where_to_buy")).")
        }

        var item = CatalogItem(
            id: try required("id"),
            name: try required("name"),
            brand: text("brand"),
            category: text("category"),
            type: text("type"),
            price: try price(from: row, rateDay: day("fx_date")),
            isPriceEnteredByHand: !text("price_entered_by").isEmpty,
            url: try link("url"),
            imageURLs: try links("image_url") + links("more_image_urls"),
            buyIn: buyIn,
            recommendedBy: text("found_through"),
            recommendedByURL: try link("found_through_url"),
            details: text("description"),
            notes: text("notes"),
            dayAdded: try day("date_added")
        )
        (item.related, item.relatedByMaggie, item.relatedRemoved) = (ids("related_items"), ids("related_items_by_maggie"), ids("removed_related_items"))
        return item
    }

    /// A row can have a currency and no amount. That isn't a price.
    private static func price(from row: [String: String], rateDay: String?) throws -> PriceDetails? {
        func amount(_ column: String) throws -> Decimal? {
            guard let text = row[column], !text.isEmpty else { return nil }
            guard let value = Prices.decimal(text) else { throw Problem(reason: "\(column) isn't a number: \(text).") }
            return value
        }
        let usd = try amount("price_usd")
        let original = try amount("original_price")
        let rate = try amount("fx_rate_to_usd")
        if usd == nil, original == nil { return nil }
        let waiting = (row["original_currency"] ?? "").uppercased()
        if usd == nil, let original, rate == nil, waiting != "USD", waiting.wholeMatch(of: /[A-Z]{3}/) != nil {
            // It hasn't been converted yet. The app does that when it next opens.
            return PriceDetails(originalAmount: original, originalCurrency: waiting, usd: nil)
        }
        guard let usd, let original else { throw Problem(reason: "Has only one of price_usd and original_price.") }

        let currency = (row["original_currency"] ?? "").uppercased()
        guard currency.wholeMatch(of: /[A-Z]{3}/) != nil else { throw Problem(reason: "The price has no currency.") }
        if currency != "USD" {
            guard let rate, rateDay != nil else { throw Problem(reason: "The \(currency) price has no exchange rate or date.") }
            guard abs(original * rate - usd) <= Decimal(string: "0.01")! else {
                throw Problem(reason: "price_usd doesn't match original_price at the given rate.")
            }
        } else if usd != original {
            throw Problem(reason: "price_usd and original_price differ, but both are in dollars.")
        }
        return PriceDetails(
            originalAmount: original, originalCurrency: currency,
            exchangeRate: currency == "USD" ? nil : rate, rateDay: currency == "USD" ? nil : rateDay, usd: usd)
    }
}
