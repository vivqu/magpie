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
    /// Photos from the shop that aren't needed.
    public var unusedImageURLs: [String]
    public var buyIn: BuyIn
    public var recommendedBy: String
    public var recommendedByURL: String?
    public var details: String
    public var notes: String
    /// yyyy-MM-dd, when the file has it.
    public var dayAdded: String?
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
        func text(_ column: String) -> String { row[column] ?? "" }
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
        default: throw Problem(reason: "Unknown where_to_buy: \(text("where_to_buy")).")
        }

        return CatalogItem(
            id: try required("id"),
            name: try required("name"),
            brand: text("brand"),
            category: try required("category"),
            type: text("type"),
            price: try price(from: row, rateDay: day("fx_date")),
            isPriceEnteredByHand: !text("price_entered_by").isEmpty,
            url: try link("url"),
            imageURLs: try links("image_url") + links("more_image_urls"),
            unusedImageURLs: try links("unused_image_urls"),
            buyIn: buyIn,
            recommendedBy: text("found_through"),
            recommendedByURL: try link("found_through_url"),
            details: text("description"),
            notes: text("notes"),
            dayAdded: try day("date_added")
        )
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
