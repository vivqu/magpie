import Foundation

/// One day's rate into US dollars.
public struct ExchangeRate: Equatable, Sendable {
    public let toUSD: Decimal
    /// yyyy-MM-dd. On weekends and holidays this is the last working day.
    public let day: String

    public init(toUSD: Decimal, day: String) {
        self.toUSD = toUSD
        self.day = day
    }
}

/// European Central Bank rates from Frankfurter. It's sent a currency code and nothing else.
public struct ExchangeRates: Sendable {
    private let session: URLSession

    public init(configuration: URLSessionConfiguration = .ephemeral) {
        configuration.timeoutIntervalForRequest = 15
        session = URLSession(configuration: configuration)
    }

    /// The latest rate. Nil when offline, or when the bank has no rate for the currency.
    public func latest(from currency: String) async -> ExchangeRate? {
        guard currency.wholeMatch(of: /[A-Z]{3}/) != nil, currency != "USD",
              let url = URL(string: "https://api.frankfurter.dev/v1/latest?base=\(currency)&symbols=USD"),
              let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return Self.read(data, currency: currency)
    }

    static func read(_ data: Data, currency: String) -> ExchangeRate? {
        struct Reply: Decodable {
            let base: String
            let date: String
            let rates: [String: Decimal]
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data), reply.base == currency,
              reply.date.wholeMatch(of: /\d{4}-\d{2}-\d{2}/) != nil,
              let rate = reply.rates["USD"], rate > 0 else { return nil }
        return ExchangeRate(toUSD: rate, day: reply.date)
    }
}

extension PriceDetails {
    /// The same price with its dollars worked out. Leaves a price that already has them alone.
    public func converted(at rate: ExchangeRate?) -> PriceDetails {
        guard usd == nil, originalCurrency != "USD", let rate else { return self }
        return PriceDetails(originalAmount: originalAmount, originalCurrency: originalCurrency, exchangeRate: rate.toUSD,
                            rateDay: rate.day, usd: Prices.rounded(originalAmount * rate.toUSD))
    }
}
