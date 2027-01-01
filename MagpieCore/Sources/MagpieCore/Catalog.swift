import Foundation

/// One item from a CSV file, checked and ready to store.
public struct CatalogItem: Equatable, Sendable {
    public var id: String
    public var name: String
    public var brand: String
    public var category: String
    public var type: String
    public var price: PriceDetails?
    /// True when the user gave the price.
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
    /// The ids of related items: the links the user made, the ones Maggie made, and the ones the user removed.
    public var related: [String] = []
    public var relatedByMaggie: [String] = []
    public var relatedRemoved: [String] = []
    /// True for something the user has.
    public var isOwned = false
    public var size = ""
    public var fit = ""
    /// yyyy-MM-dd, when it's known.
    public var dayBought: String?

    public init(id: String, name: String, brand: String, category: String, type: String, price: PriceDetails?, isPriceEnteredByHand: Bool, url: String?,
                imageURLs: [String], buyIn: BuyIn, recommendedBy: String, recommendedByURL: String?, details: String, notes: String, dayAdded: String?) {
        (self.id, self.name, self.brand, self.category, self.type) = (id, name, brand, category, type)
        (self.price, self.isPriceEnteredByHand, self.url, self.imageURLs, self.buyIn) = (price, isPriceEnteredByHand, url, imageURLs, buyIn)
        (self.recommendedBy, self.recommendedByURL, self.details, self.notes, self.dayAdded) = (recommendedBy, recommendedByURL, details, notes, dayAdded)
    }
}

public struct CatalogFailure: Equatable, Sendable {
    /// The row a spreadsheet shows it on, with the column names on row 1.
    public let row: Int
    public let id: String
    /// A whole sentence, for the person who made the file.
    public let reason: String
}

public struct CatalogResult: Sendable {
    public var items: [CatalogItem] = []
    /// Rows that were left out, and why.
    public var failures: [CatalogFailure] = []

    /// At 40% or more, the file needs fixing as a whole, and none of it is added.
    public var hasManyFailures: Bool { !failures.isEmpty && failures.count * 10 >= (items.count + failures.count) * 4 }
}

/// What a file turned out to be, before any of it is added.
public enum CatalogFile: Sendable {
    case notCSV
    /// The names of the columns it doesn't have, in the usual order.
    case missingColumns([String])
    case rows(CatalogResult)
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
        "owned", "size", "fit", "date_bought",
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
                item.price?.rateDay ?? "", item.isPriceEnteredByHand ? "me" : "",
                item.url ?? "", item.imageURLs.first ?? "", item.imageURLs.dropFirst().joined(separator: " "), buyIn,
                safe(item.recommendedBy), item.recommendedByURL ?? "", safe(item.details), safe(item.notes), item.dayAdded ?? "",
                item.related.joined(separator: " "), item.relatedByMaggie.joined(separator: " "), item.relatedRemoved.joined(separator: " "),
                item.isOwned ? "yes" : "", safe(item.size), safe(item.fit), item.dayBought ?? "",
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

    /// Checks a file someone chose, which could be anything.
    public static func read(_ data: Data) -> CatalogFile {
        guard let text = String(data: data, encoding: .utf8) else { return .notCSV }
        return read(text)
    }

    public static func read(_ text: String) -> CatalogFile {
        // Files that aren't text have control characters. Web pages, JSON and rich text can have commas, but don't start with a column's name.
        let isBinary = text.unicodeScalars.contains { $0.value < 32 && !"\t\n\r\u{0B}\u{0C}".unicodeScalars.contains($0) }
        let first = text.first { !$0.isWhitespace && $0 != "\u{FEFF}" }
        guard !isBinary, let first, !"<{[".contains(first) else { return .notCSV }
        let records = CSV.parse(text)
        guard let header = records.first, !header.isUnclosed else { return .notCSV }
        let names = header.fields.map { $0.trimmingCharacters(in: .whitespaces) }
        let missing = requiredColumns.filter { !names.contains($0) }
        // One name that isn't a column's is a line of ordinary text.
        guard names.count > 1 || missing.count < requiredColumns.count else { return .notCSV }
        guard missing.isEmpty else { return .missingColumns(missing) }
        return .rows(rows(records.dropFirst(), columns: names))
    }

    /// The rows of a file that's known to be a collection. Anything else has none.
    public static func parse(_ text: String) -> CatalogResult {
        if case .rows(let result) = read(text) { result } else { CatalogResult() }
    }

    private static func rows(_ records: some Sequence<CSV.Record>, columns: [String]) -> CatalogResult {
        var result = CatalogResult()
        var seen: Set<String> = []
        // Spreadsheets write empty rows as nothing but commas.
        for record in records where record.fields.contains(where: { !$0.allSatisfy(\.isWhitespace) }) {
            let row = Dictionary(zip(columns, record.fields.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }),
                                 uniquingKeysWith: { first, _ in first })
            let id = row["id"] ?? ""
            do {
                guard !record.isUnclosed else {
                    throw Problem(reason: "A quotation mark is never closed, so any rows after this one can’t be read either.")
                }
                guard record.fields.count == columns.count else {
                    let hint = record.fields.count > columns.count ? " Text with a comma in it needs quotation marks around it." : ""
                    throw Problem(reason: "It has \(record.fields.count) column\(record.fields.count == 1 ? "" : "s") instead of \(columns.count).\(hint)")
                }
                let item = try item(from: row)
                guard seen.insert(item.id).inserted else { throw Problem(reason: "Its id, “\(short(item.id))”, is already used by a row above.") }
                result.items.append(item)
            } catch {
                let reason = (error as? Problem)?.reason ?? error.localizedDescription
                result.failures.append(CatalogFailure(row: record.row, id: id, reason: reason))
            }
        }
        return result
    }

    private static func item(from row: [String: String]) throws -> CatalogItem {
        func text(_ column: String) -> String { unsafe(row[column] ?? "") }
        func ids(_ column: String) -> [String] { text(column).split(separator: " ").map(String.init) }
        func required(_ column: String) throws -> String {
            guard !text(column).isEmpty else { throw Problem(reason: "It has no \(column).") }
            return text(column)
        }
        func link(_ column: String) throws -> String? {
            guard !text(column).isEmpty else { return nil }
            guard let url = URL(string: text(column)), ["http", "https"].contains(url.scheme?.lowercased()), url.host() != nil
            else { throw Problem(reason: "The link in \(column) has to be a web address, such as https://example.com.") }
            return text(column)
        }
        /// Addresses are separated by spaces, which they can't contain themselves.
        func links(_ column: String) throws -> [String] {
            try text(column).split(separator: " ").map { address in
                guard let url = URL(string: String(address)), ["http", "https"].contains(url.scheme?.lowercased()), url.host() != nil
                else { throw Problem(reason: "The link in \(column) has to be a web address, such as https://example.com.") }
                return String(address)
            }
        }
        func day(_ column: String) throws -> String? {
            guard !text(column).isEmpty else { return nil }
            guard text(column).wholeMatch(of: /\d{4}-\d{2}-\d{2}/) != nil,
                  (try? Date(text(column), strategy: .iso8601.year().month().day())) != nil
            else { throw Problem(reason: "The date “\(short(text(column)))” has to look like 2027-01-15.") }
            return text(column)
        }

        let buyIn: BuyIn = switch text("where_to_buy").lowercased() {
        case "": .anywhere
        case "uk brand": .uk
        case "european brand": .europe
        case "us only": .usa
        case "chinese brand": .china
        case "korean brand": .korea
        default: throw Problem(reason: "“\(short(text("where_to_buy")))” isn’t one of the choices for where_to_buy.")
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
        item.isOwned = switch text("owned").lowercased() {
        case "": false
        case "yes": true
        default: throw Problem(reason: "“\(short(text("owned")))” has to be yes or blank in owned.")
        }
        (item.size, item.fit, item.dayBought) = (text("size"), text("fit"), try day("date_bought"))
        return item
    }

    /// A row can have a currency and no amount. That isn't a price.
    private static func price(from row: [String: String], rateDay: String?) throws -> PriceDetails? {
        func amount(_ column: String, _ name: String, example: String) throws -> Decimal? {
            guard let text = row[column], !text.isEmpty else { return nil }
            guard let value = Prices.decimal(text) else {
                throw Problem(reason: "The \(name) “\(short(text))” has to be a plain number, such as \(plain(text) ?? example).")
            }
            return value
        }
        let usd = try amount("price_usd", "price", example: "1299.00")
        let original = try amount("original_price", "price", example: "1299.00")
        let rate = try amount("fx_rate_to_usd", "exchange rate", example: "1.25")
        if usd == nil, original == nil { return nil }

        let currency = (row["original_currency"] ?? "").uppercased()
        guard !currency.isEmpty else { throw Problem(reason: "The price has no currency, such as USD.") }
        guard currency.wholeMatch(of: /[A-Z]{3}/) != nil else {
            throw Problem(reason: "The currency “\(short(row["original_currency"] ?? ""))” has to be a three-letter code, such as USD.")
        }
        guard let original else { throw Problem(reason: "The price has to be in original_price too.") }
        guard let usd else {
            guard currency != "USD" else { throw Problem(reason: "A price in dollars has to be in price_usd too.") }
            guard rate == nil else { throw Problem(reason: "It has an exchange rate but no price_usd. Leave both blank, and Magpie converts the price.") }
            // It hasn't been converted yet. The app does that when it next opens.
            return PriceDetails(originalAmount: original, originalCurrency: currency, usd: nil)
        }
        if currency != "USD" {
            guard let rate, rateDay != nil else {
                throw Problem(reason: "The \(currency) price has no exchange rate or date. Leave price_usd blank, and Magpie converts it.")
            }
            guard abs(original * rate - usd) <= Decimal(string: "0.01")! else {
                throw Problem(reason: "price_usd doesn’t match original_price at that exchange rate.")
            }
        } else if usd != original {
            throw Problem(reason: "price_usd and original_price are different, but both are in dollars.")
        }
        return PriceDetails(
            originalAmount: original, originalCurrency: currency,
            exchangeRate: currency == "USD" ? nil : rate, rateDay: currency == "USD" ? nil : rateDay, usd: usd)
    }

    /// The number someone probably meant: "$1,299" is 1299.00.
    private static func plain(_ text: String) -> String? {
        guard let number = text.firstMatch(of: /\d[\d.,]*/), let value = ProductPage.amount(String(number.0)) else { return nil }
        return value.formatted(.number.precision(.fractionLength(2...)).grouping(.never).locale(Locale(identifier: "en_US")))
    }

    /// The start of something from the file, to repeat in a reason.
    private static func short(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        return line.count > 40 ? line.prefix(40) + "…" : line
    }
}
