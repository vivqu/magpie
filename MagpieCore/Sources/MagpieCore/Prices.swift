import Foundation

/// A price as the shop shows it, plus what it came to in US dollars and how that was worked out.
public struct PriceDetails: Equatable, Sendable {
    public var originalAmount: Decimal
    public var originalCurrency: String
    /// Nil when the original price is already in dollars.
    public var exchangeRate: Decimal?
    /// The day of the rate, as yyyy-MM-dd. Kept as text so it can't shift with the time zone.
    public var rateDay: String?
    /// Nil until the price has been converted.
    public var usd: Decimal?

    public init(originalAmount: Decimal, originalCurrency: String, exchangeRate: Decimal? = nil, rateDay: String? = nil, usd: Decimal?) {
        self.originalAmount = originalAmount
        self.originalCurrency = originalCurrency
        self.exchangeRate = exchangeRate
        self.rateDay = rateDay
        self.usd = usd
    }
}

public enum Prices {
    /// Parses a plain decimal such as "42.16". Rejects anything with other text in it.
    public static func decimal(_ text: String) -> Decimal? {
        guard text.wholeMatch(of: /\d+(\.\d+)?/) != nil else { return nil }
        return Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))
    }

    /// Whole dollars, as shown in the All grid: "$2,700".
    public static func wholeDollars(_ amount: Decimal) -> String {
        amount.formatted(
            .currency(code: "USD").precision(.fractionLength(0)).rounded(rule: .toNearestOrAwayFromZero)
                .locale(Locale(identifier: "en_US"))
        )
    }

    /// A price in its own currency, as a shop would show it: "£245", "€33.50", "¥4,000".
    public static func original(_ amount: Decimal, currency: String) -> String {
        let isWhole = rounded(amount, places: 0) == amount
        let style = Decimal.FormatStyle.Currency(code: currency, locale: Locale(identifier: "en_US"))
        return amount.formatted(isWhole ? style.precision(.fractionLength(0)) : style)
    }

    /// What the user typed into the price field, such as "1,299" or "£33.50". Nil when it isn't an amount.
    public static func typed(_ text: String) -> Decimal? {
        guard text.contains(where: \.isNumber), !text.contains(where: \.isLetter), !text.contains("-") else { return nil }
        return ProductPage.amount(text)
    }

    /// The price for a new amount. The old rate is reused when the currency is the same.
    /// Another currency uses the rate given, or stays unconverted until there is one.
    public static func edited(_ old: PriceDetails?, amount: Decimal, currency: String, rate: ExchangeRate? = nil) -> PriceDetails {
        if let old, old.originalAmount == amount, old.originalCurrency == currency { return old }
        if currency == "USD" {
            return PriceDetails(originalAmount: amount, originalCurrency: currency, usd: amount)
        }
        if let old, old.originalCurrency == currency, let rate = old.exchangeRate {
            return PriceDetails(originalAmount: amount, originalCurrency: currency, exchangeRate: rate, rateDay: old.rateDay,
                                usd: rounded(amount * rate))
        }
        return PriceDetails(originalAmount: amount, originalCurrency: currency, usd: nil).converted(at: rate)
    }

    /// "£245 at 1.2775, 24 Dec". Nil when the price is already in dollars.
    public static func conversionNote(_ price: PriceDetails) -> String? {
        guard price.originalCurrency != "USD" else { return nil }
        guard price.usd != nil, let rate = price.exchangeRate else { return "Converts when you’re back online" }
        var note = "\(original(price.originalAmount, currency: price.originalCurrency)) at \(rate)"
        if let day = price.rateDay, let date = try? Date(day, strategy: .iso8601.year().month().day()) {
            var style = Date.FormatStyle(locale: Locale(identifier: "en_GB")).day().month(.abbreviated)
            style.timeZone = .gmt
            note += ", \(date.formatted(style))"
        }
        return note
    }

    /// The price in dollars, or in its own currency until it has been converted.
    public static func main(_ price: PriceDetails) -> String {
        price.usd.map(wholeDollars) ?? original(price.originalAmount, currency: price.originalCurrency)
    }

    public static func rounded(_ amount: Decimal, places: Int = 2) -> Decimal {
        var input = amount
        var output = Decimal()
        NSDecimalRound(&output, &input, places, .plain)
        return output
    }
}

/// The choices in the Price filter. Each band includes its lower end and stops short of its upper end.
public enum PriceBand: String, CaseIterable, Identifiable, Sendable {
    case any, under50, from50, from100, from250, from500

    public var id: Self { self }

    public var label: String {
        switch self {
        case .any: "Any"
        case .under50: "Under $50"
        case .from50: "$50 to $100"
        case .from100: "$100 to $250"
        case .from250: "$250 to $500"
        case .from500: "$500 and up"
        }
    }

    /// An item with no price, or one that hasn't been converted yet, only shows under Any.
    public func contains(_ price: PriceDetails?) -> Bool {
        if self == .any { return true }
        guard let usd = price?.usd else { return false }
        return switch self {
        case .any: true
        case .under50: usd < 50
        case .from50: usd >= 50 && usd < 100
        case .from100: usd >= 100 && usd < 250
        case .from250: usd >= 250 && usd < 500
        case .from500: usd >= 500
        }
    }
}

public enum BuyIn: String, CaseIterable, Identifiable, Sendable {
    case anywhere, uk, europe, usa, china, korea

    public var id: Self { self }

    public var label: String {
        switch self {
        case .anywhere: "Anywhere"
        case .uk: "UK"
        case .europe: "Europe"
        case .usa: "USA"
        case .china: "China"
        case .korea: "Korea"
        }
    }

    /// The short tag shown beside a brand. Items sold anywhere have none.
    public var tag: String? {
        switch self {
        case .anywhere: nil
        case .uk: "UK"
        case .europe: "EU"
        case .usa: "US"
        case .china: "CN"
        case .korea: "KR"
        }
    }

    /// As a filter, Anywhere shows everything, and any other place shows only items with that tag.
    public func includes(_ item: BuyIn) -> Bool {
        self == .anywhere || self == item
    }
}

/// The two sort directions in the Price menu.
public enum PriceOrder: String, CaseIterable, Identifiable, Sendable {
    case lowToHigh, highToLow

    public var id: Self { self }

    public var label: String {
        switch self {
        case .lowToHigh: "Low to high"
        case .highToLow: "High to low"
        }
    }

    /// Compares US dollars. Items without a dollar price stay last in both directions, and ties keep their order.
    public func sorted<Element>(_ elements: [Element], usd: (Element) -> Decimal?) -> [Element] {
        let keyed = elements.enumerated().map { (offset: $0.offset, element: $0.element, usd: usd($0.element)) }
        return keyed.sorted { a, b in
            switch (a.usd, b.usd) {
            case let (x?, y?) where x != y: self == .lowToHigh ? x < y : x > y
            case (_?, nil): true
            case (nil, _?): false
            default: a.offset < b.offset
            }
        }.map(\.element)
    }
}
