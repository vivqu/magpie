import Foundation
import Testing
@testable import MagpieCore

@Suite struct CSVTests {
    @Test func quotesCommasAndLineBreaks() {
        let records = CSV.parse("a,b\r\n\"x, y\",\"say \"\"hi\"\"\"\r\n\r\n\"two\nlines\",\n\"\",z")
        #expect(records.map(\.fields) == [["a", "b"], ["x, y", "say \"hi\""], ["two\nlines", ""], ["", "z"]])
        #expect(records.map(\.line) == [1, 2, 4, 6])
    }
}

@Suite struct CatalogTests {
    static let header = "id,status,brand,name,category,type,price_usd,original_price,original_currency,fx_rate_to_usd,fx_date,url,image_url,where_to_buy,saving_for,boards,found_through,found_through_url,rating,description,notes,size,secondhand_ok,target_price_usd,date_added"

    static func realCatalog() throws -> CatalogResult {
        let repo = URL(filePath: #filePath).appending(path: "../../../../").standardized
        return Catalog.parse(try String(contentsOf: repo.appending(path: "catalog.csv"), encoding: .utf8))
    }

    /// The expected numbers were counted from the file with a separate Python script.
    @Test func realCatalogImportsWhole() throws {
        let result = try Self.realCatalog()
        #expect(result.failures.isEmpty)
        #expect(result.items.count == 104)
        #expect(result.items.count { $0.url != nil } == 103)
        #expect(result.items.count { $0.price != nil } == 78)
        #expect(result.items.count { $0.imageURL != nil } == 0)
        #expect(result.items.count { $0.buyIn == .uk } == 8)
        #expect(result.items.count { $0.buyIn == .europe } == 5)
        #expect(Dictionary(grouping: result.items, by: \.category).mapValues(\.count) == [
            "Clothes": 39, "Home": 26, "Jewelry": 16, "Beauty": 11, "Shoes": 4,
            "Bags": 2, "Tech": 2, "Hobbies": 2, "Pets": 1, "Exercise": 1,
        ])
    }

    @Test func badRowsAreReportedAndTheRestKept() {
        let rows = [
            "a,wanted,B,Good,Home,Lamp,10.00,10.00,USD,,,https://example.com/a,,,,,,,,,,,,,",
            "b,wanted,B,,Home,Lamp,,,,,,,,,,,,,,,,,,,",
            "c,wanted,B,Bad price,Home,Lamp,ten,10,USD,,,,,,,,,,,,,,,,",
            "d,wanted,B,No rate,Home,Lamp,12,10,GBP,,,,,,,,,,,,,,,,",
            "e,wanted,B,Wrong sum,Home,Lamp,50.00,10.00,GBP,1.25,2026-12-24,,,,,,,,,,,,,,",
            "f,wanted,B,Bad link,Home,Lamp,,,,,,javascript:alert(1),,,,,,,,,,,,,",
            "a,wanted,B,Again,Home,Lamp,,,,,,,,,,,,,,,,,,,",
            "g,short row",
        ]
        let result = Catalog.parse(([Self.header] + rows).joined(separator: "\n"))
        #expect(result.items.map(\.id) == ["a"])
        #expect(result.failures.map(\.id) == ["b", "c", "d", "e", "f", "a", "g"])
        #expect(result.failures.map(\.line) == [3, 4, 5, 6, 7, 8, 9])
    }

    @Test func missingColumnsStopTheImport() {
        #expect(Catalog.parse("id,name\n1,x").failures.count == 1)
        #expect(Catalog.parse("").failures.count == 1)
    }
}

@Suite struct PriceTests {
    @Test func wholeDollars() {
        #expect(Prices.wholeDollars(2700) == "$2,700")
        #expect(Prices.wholeDollars(Decimal(string: "312.99")!) == "$313")
        #expect(Prices.wholeDollars(Decimal(string: "42.5")!) == "$43")
    }

    @Test func everyPriceFallsInExactlyOneBand() throws {
        let bands = PriceBand.allCases.filter { $0 != .any }
        for item in try CatalogTests.realCatalog().items {
            #expect(bands.count { $0.contains(item.price?.usd) } == 1)
        }
        #expect(PriceBand.from50.contains(50) && !PriceBand.from50.contains(100))
        #expect(PriceBand.from500.contains(500) && !PriceBand.under50.contains(nil))
    }
}
