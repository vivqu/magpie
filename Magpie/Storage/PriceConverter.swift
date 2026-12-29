import Foundation
import MagpieCore
import SwiftData

/// Works out dollars for prices saved while offline. It never touches a price that already has them.
@MainActor
enum PriceConverter {
    static func run(in context: ModelContext, rate: @Sendable (String) async -> ExchangeRate?) async throws {
        let waiting = try context.fetch(FetchDescriptor<Price>(predicate: #Predicate { $0.usd == nil }))
        for currency in Set(waiting.map(\.originalCurrency)).sorted() where currency != "USD" {
            guard let found = await rate(currency) else { continue }
            // The user may have changed or deleted some in the meantime.
            for price in try context.fetch(FetchDescriptor<Price>(predicate: #Predicate { $0.usd == nil && $0.originalCurrency == currency })) {
                let converted = price.details.converted(at: found)
                price.exchangeRate = converted.exchangeRate
                price.rateDay = converted.rateDay
                price.usd = converted.usd
            }
        }
        if context.hasChanges { try context.save() }
    }
}
