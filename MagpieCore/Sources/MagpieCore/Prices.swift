import Foundation

/// A price as the shop shows it, plus what it came to in US dollars and how that was worked out.
public struct PriceDetails: Equatable, Sendable {
    public var originalAmount: Decimal
    public var originalCurrency: String
    /// Nil when the original price is already in dollars.
    public var exchangeRate: Decimal?
    /// The day of the rate, as yyyy-MM-dd. Kept as text so it can't shift with the time zone.
    public var rateDay: String?
    public var usd: Decimal

    public init(originalAmount: Decimal, originalCurrency: String, exchangeRate: Decimal? = nil, rateDay: String? = nil, usd: Decimal) {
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

    public static func rounded(_ amount: Decimal, places: Int = 2) -> Decimal {
        var input = amount
        var output = Decimal()
        NSDecimalRound(&output, &input, places, .plain)
        return output
    }
}

/// The choices in the Price filter. Each band includes its lower end and stops short of its upper end.
public enum PriceBand: String, CaseIterable, Identifiable, Sendable {
    case any, under50, from50, from100, from250, from500, noPrice

    public var id: Self { self }

    public var label: String {
        switch self {
        case .any: "Any"
        case .under50: "Under $50"
        case .from50: "$50 to $100"
        case .from100: "$100 to $250"
        case .from250: "$250 to $500"
        case .from500: "$500 and up"
        case .noPrice: "No price"
        }
    }

    public func contains(_ usd: Decimal?) -> Bool {
        if self == .any { return true }
        guard let usd else { return self == .noPrice }
        return switch self {
        case .any: true
        case .under50: usd < 50
        case .from50: usd >= 50 && usd < 100
        case .from100: usd >= 100 && usd < 250
        case .from250: usd >= 250 && usd < 500
        case .from500: usd >= 500
        case .noPrice: false
        }
    }
}

public enum BuyIn: String, CaseIterable, Identifiable, Sendable {
    case anywhere, uk, europe

    public var id: Self { self }

    public var label: String {
        switch self {
        case .anywhere: "Anywhere"
        case .uk: "UK"
        case .europe: "Europe"
        }
    }

    /// The short tag shown beside a brand. Items sold anywhere have none.
    public var tag: String? {
        switch self {
        case .anywhere: nil
        case .uk: "UK"
        case .europe: "EU"
        }
    }

    /// As a filter, Anywhere shows everything, and UK or Europe shows only items with that tag.
    public func includes(_ item: BuyIn) -> Bool {
        self == .anywhere || self == item
    }
}
