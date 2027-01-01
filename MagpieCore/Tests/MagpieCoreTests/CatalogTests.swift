import Foundation
import Testing
@testable import MagpieCore

@Suite struct CSVTests {
    @Test func quotesCommasAndLineBreaks() {
        let records = CSV.parse("a,b\r\n\"x, y\",\"say \"\"hi\"\"\"\r\n\r\n\"two\nlines\",\n\"\",z")
        #expect(records.map(\.fields) == [["a", "b"], ["x, y", "say \"hi\""], ["two\nlines", ""], ["", "z"]])
        #expect(records.map(\.row) == [1, 2, 4, 5])
    }
}

@Suite struct CatalogTests {
    static let header = "id,status,brand,name,category,type,price_usd,original_price,original_currency,fx_rate_to_usd,fx_date,price_entered_by,url,image_url,where_to_buy,saving_for,boards,found_through,found_through_url,description,notes,size,secondhand_ok,target_price_usd,date_added"

    static func sample(_ file: String = "MagpieTests/sample-collection.csv") throws -> CatalogResult {
        let repo = URL(filePath: #filePath).appending(path: "../../../../").standardized
        return Catalog.parse(try String(contentsOf: repo.appending(path: file), encoding: .utf8))
    }

    /// The expected numbers were counted from the file with a separate Python script.
    @Test func theSampleImportsWhole() throws {
        let result = try Self.sample()
        #expect(result.failures.isEmpty)
        #expect(result.items.count == 104)
        #expect(result.items.count { $0.url != nil } == 103)
        #expect(result.items.count { $0.price != nil } == 96)
        #expect(result.items.filter(\.isPriceEnteredByHand).map(\.id) == ["item-087", "item-089", "item-100"])
        #expect(result.items.contains { $0.imageURLs.count > 1 })
        #expect(result.items.count { $0.buyIn == .uk } == 8)
        #expect(result.items.count { $0.buyIn == .europe } == 5)
        #expect(Dictionary(grouping: result.items, by: \.category).mapValues(\.count) == [
            "Clothes": 39, "Home": 26, "Jewelry": 16, "Beauty": 11, "Shoes": 4,
            "Bags": 2, "Tech": 2, "Hobbies": 2, "Pets": 1, "Exercise": 1,
        ])
    }

    /// The file people copy to bring in their own list, see GETTING_STARTED.md.
    @Test func theExampleFileCanBeImported() throws {
        let result = try Self.sample("example.csv")
        #expect(result.failures.isEmpty && result.items.map(\.name) == ["Wool scarf", "Blue mug", "Reading lamp"])
        #expect(result.items[0].price?.usd == 45 && result.items[2].price == nil)
        // Pounds wait for the day's rate.
        #expect(result.items[1].price?.originalCurrency == "GBP" && result.items[1].price?.usd == nil && result.items[1].buyIn == .uk)
    }

    /// GETTING_STARTED.md gives Claude the first row to use, which is the example's.
    @Test func aFileMadeFromTheGuideCanBeImported() throws {
        let repo = URL(filePath: #filePath).appending(path: "../../../../").standardized
        let guide = try String(contentsOf: repo.appending(path: "GETTING_STARTED.md"), encoding: .utf8)
        let columns = String(try #require(guide.firstMatch(of: /`(id,brand,[a-z_,]+)`/)).1)
        #expect(try String(contentsOf: repo.appending(path: "example.csv"), encoding: .utf8).hasPrefix(columns + "\n"))
        #expect(columns.split(separator: ",").count == 19)
        let rows = [
            "my-001,Example Studio,Wool scarf,Clothes,Scarves,45.00,45.00,USD,,,,https://example.com/scarf,,US only,A friend,,Dark green.,,2027-01-15",
            "my-002,Example Pottery,Blue mug,Home,Kitchen,,18.50,GBP,,,,https://example.com/mug,,UK brand,,,,,",
            "my-003,,Reading lamp,,,,,,,,,,,,,,,,",
        ]
        let result = Catalog.parse(([columns] + rows).joined(separator: "\n"))
        #expect(result.failures.isEmpty && result.items.map(\.name) == ["Wool scarf", "Blue mug", "Reading lamp"])
        #expect(result.items.map { $0.price?.usd } == [45, nil, nil])
        #expect(result.items[1].price?.originalAmount == Decimal(string: "18.50") && result.items[1].price?.originalCurrency == "GBP")
    }

    @Test func badRowsAreReportedAndTheRestKept() {
        let rows = [
            "a,wanted,B,Good,Home,Lamp,10.00,10.00,USD,,,,https://example.com/a,,,,,,,,,,,,",
            "b,wanted,B,,Home,Lamp,,,,,,,,,,,,,,,,,,,",
            "c,wanted,B,Bad price,Home,Lamp,ten,10,USD,,,,,,,,,,,,,,,,",
            "d,wanted,B,No rate,Home,Lamp,12,10,GBP,,,,,,,,,,,,,,,,",
            "e,wanted,B,Wrong sum,Home,Lamp,50.00,10.00,GBP,1.25,2026-12-24,,,,,,,,,,,,,,",
            "f,wanted,B,Bad link,Home,Lamp,,,,,,,javascript:alert(1),,,,,,,,,,,,",
            "a,wanted,B,Again,Home,Lamp,,,,,,,,,,,,,,,,,,,",
            "g,short row",
        ]
        let result = Catalog.parse(([Self.header] + rows).joined(separator: "\n"))
        #expect(result.items.map(\.id) == ["a"])
        #expect(result.failures.map(\.id) == ["b", "c", "d", "e", "f", "a", "g"])
        #expect(result.failures.map(\.row) == [3, 4, 5, 6, 7, 8, 9])
    }

    @Test func anExportReadsBackTheSame() throws {
        var items = try Self.sample().items
        items[0].notes = "Two lines,\nwith \"quotes\" and an é"
        items[1].name = "=HYPERLINK(\"https://bad.example\")"
        items[2].details = "'-already has one"
        items[3].notes = "'90s style"
        items[4].price = PriceDetails(originalAmount: Decimal(string: "33.5")!, originalCurrency: "EUR", usd: nil)
        (items[5].related, items[5].relatedByMaggie, items[5].relatedRemoved) = (["item-001", "added-1a"], ["item-002"], ["item-003"])
        for (index, place) in BuyIn.allCases.enumerated() { items[10 + index].buyIn = place }
        items[6].dayAdded = "2026-12-26"
        (items[7].isOwned, items[7].size, items[7].fit, items[7].dayBought) = (true, "-4", "Snug, \"but fine\"", "2027-01-01")
        let text = Catalog.text(for: items)
        let result = Catalog.parse(text)
        #expect(result.failures.isEmpty && result.items == items)
        #expect(Catalog.text(for: result.items) == text)
        // Nothing a spreadsheet would run.
        #expect(CSV.parse(text).dropFirst().allSatisfy { row in row.fields.allSatisfy { !"=+-@".contains($0.first ?? " ") } })
    }

    static let columns = Catalog.requiredColumns.joined(separator: ",")

    /// One row of the 19 columns, with only what's given filled in.
    static func row(_ values: [String: String]) -> String {
        CSV.write([Catalog.requiredColumns.map { values[$0] ?? "" }]).trimmingCharacters(in: .newlines)
    }

    static func file(_ rows: [String]) -> String { ([columns] + rows).joined(separator: "\n") }

    private func missing(_ text: String) -> [String]? {
        if case .missingColumns(let names) = Catalog.read(text) { names } else { nil }
    }

    private func isNotCSV(_ file: CatalogFile) -> Bool { if case .notCSV = file { true } else { false } }

    @Test func missingColumnsStopTheImport() {
        #expect(missing("id,name\n1,x")?.count == 17)
        #expect(missing("Title,Price,Link\nMug,5,x") == Catalog.requiredColumns)
        #expect(missing("name\nMug")?.count == 18)
        let without = { (names: [String]) in Catalog.requiredColumns.filter { !names.contains($0) }.joined(separator: ",") + "\n" }
        #expect(missing(without(["url"])) == ["url"])
        #expect(missing(without(["date_added", "url", "original_currency"])) == ["original_currency", "url", "date_added"])
        #expect(Catalog.parse("id,name\n1,x").items.isEmpty)
    }

    /// What's owned came later, so a file can have those columns or not.
    @Test func whatIsOwnedIsOptional() {
        let old = Catalog.parse(Self.file([Self.row(["id": "a", "name": "Mug"])])).items.first
        #expect(old?.isOwned == false && old?.size == "" && old?.fit == "" && old?.dayBought == nil)
        func read(_ owned: String, _ day: String = "") -> CatalogResult {
            Catalog.parse("\(Self.columns),owned,size,fit,date_bought\n\(Self.row(["id": "a", "name": "Mug"])),\(owned),M,Fits well,\(day)")
        }
        let new = read("Yes", "2024-05-06").items.first
        #expect(new?.isOwned == true && new?.size == "M" && new?.fit == "Fits well" && new?.dayBought == "2024-05-06")
        #expect(read("").items.first?.isOwned == false)
        #expect(read("maybe").failures.first?.reason == "“maybe” has to be yes or blank in owned.")
        #expect(read("yes", "May 2024").failures.first?.reason == "The date “May 2024” has to look like 2027-01-15.")
    }

    @Test func otherFilesArentCSV() {
        for text in ["", "  \n", "Just a note", "<!doctype html><p>a, b", "{\"a\": 1, \"b\": 2}", "{\\rtf1\\ansi, b}", "\"never closed, a, b"] {
            #expect(isNotCSV(Catalog.read(text)), "\(text)")
        }
        #expect(isNotCSV(Catalog.read(Data([0x50, 0x4B, 3, 4, 0, 0, 44, 10]))))
        #expect(isNotCSV(Catalog.read(Data([0xFF, 0xFE, 0x69, 0x00]))))
        // A byte order mark, which Excel writes, is fine.
        if case .rows(let result) = Catalog.read(Data([0xEF, 0xBB, 0xBF]) + Data(Self.file([Self.row(["id": "a", "name": "Mug"])]).utf8)) {
            #expect(result.items.map(\.name) == ["Mug"])
        } else { Issue.record("not read") }
    }

    @Test func fortyPercentIsTooMany() {
        func result(good: Int, bad: Int) -> CatalogResult {
            Catalog.parse(Self.file((0..<good).map { Self.row(["id": "g\($0)", "name": "Mug"]) } + (0..<bad).map { Self.row(["id": "b\($0)"]) }))
        }
        #expect(result(good: 3, bad: 2).hasManyFailures)
        #expect(result(good: 60, bad: 40).hasManyFailures)
        #expect(!result(good: 61, bad: 39).hasManyFailures)
        #expect(!result(good: 36, bad: 8).hasManyFailures)
        #expect(result(good: 17, bad: 27).hasManyFailures && result(good: 0, bad: 1).hasManyFailures)
        #expect(!result(good: 1, bad: 0).hasManyFailures && !result(good: 0, bad: 0).hasManyFailures)
    }

    /// As a spreadsheet counts them: the column names are row 1, blank rows count, and a note with line breaks is one row.
    @Test func rowNumbersMatchASpreadsheet() {
        let empty = String(repeating: ",", count: 18)
        let result = Catalog.parse(Self.file([Self.row(["id": "a", "name": "Mug", "notes": "Two\nor three\nlines"]), Self.row(["id": "b"]), "", empty, Self.row(["id": "c"])]))
        #expect(result.items.count == 1)
        #expect(result.failures.map(\.row) == [3, 6])
    }

    @Test func reasonsArePlain() {
        func reason(_ values: [String: String]) -> String? {
            Catalog.parse(Self.file([Self.row(["id": "a", "name": "Mug"].merging(values) { $1 })])).failures.first?.reason
        }
        #expect(reason([:]) == nil)
        #expect(reason(["name": ""]) == "It has no name.")
        #expect(reason(["id": ""]) == "It has no id.")
        for column in ["price_usd", "original_price"] {
            #expect(reason([column: "$1,299"]) == "The price “$1,299” has to be a plain number, such as 1299.00.")
        }
        #expect(reason(["original_price": "about 80"]) == "The price “about 80” has to be a plain number, such as 80.00.")
        #expect(reason(["original_price": "80-100"]) == "The price “80-100” has to be a plain number, such as 80.00.")
        #expect(reason(["original_price": "ten"]) == "The price “ten” has to be a plain number, such as 1299.00.")
        #expect(reason(["original_price": "12"]) == "The price has no currency, such as USD.")
        #expect(reason(["price_usd": "12", "original_price": "12"]) == "The price has no currency, such as USD.")
        #expect(reason(["original_price": "12", "original_currency": "euros"]) == "The currency “euros” has to be a three-letter code, such as USD.")
        #expect(reason(["original_price": "12", "original_currency": "USD"]) == "A price in dollars has to be in price_usd too.")
        #expect(reason(["original_price": "12", "original_currency": "GBP"]) == nil)
        #expect(reason(["url": "example"]) == "The link in url has to be a web address, such as https://example.com.")
        #expect(reason(["date_added": "15/1/2027"]) == "The date “15/1/2027” has to look like 2027-01-15.")
        #expect(reason(["where_to_buy": "Mars"]) == "“Mars” isn’t one of the choices for where_to_buy.")
        #expect(reason(["original_price": String(repeating: "x", count: 500)])!.count < 120)
        #expect(Catalog.parse(Self.file(["a,,Mug"])).failures.map(\.reason) == ["It has 3 columns instead of 19."])
        #expect(Catalog.parse(Self.file([Self.row(["id": "a", "name": "Mug"]) + ",\"x"])).failures.first?.reason.contains("never closed") == true)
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
        for item in try CatalogTests.sample().items where item.price != nil {
            #expect(bands.count { $0.contains(item.price) } == 1)
        }
        func usd(_ amount: Decimal) -> PriceDetails { PriceDetails(originalAmount: amount, originalCurrency: "USD", usd: amount) }
        #expect(PriceBand.from50.contains(usd(50)) && !PriceBand.from50.contains(usd(100)))
        #expect(PriceBand.from500.contains(usd(500)))
        #expect(PriceBand.allCases.filter { $0.contains(nil) } == [.any])
        let unconverted = PriceDetails(originalAmount: 20, originalCurrency: "GBP", usd: nil)
        #expect(PriceBand.allCases.filter { $0.contains(unconverted) } == [.any])
    }

    @Test func editingAPrice() {
        let old = PriceDetails(originalAmount: 245, originalCurrency: "GBP", exchangeRate: Decimal(string: "1.2775"),
                               rateDay: "2026-12-24", usd: Decimal(string: "312.99"))
        #expect(Prices.main(old) == "$313")
        #expect(Prices.conversionNote(old) == "£245 at 1.2775, 24 Dec")

        let cheaper = Prices.edited(old, amount: 223, currency: "GBP")
        #expect(Prices.main(cheaper) == "$285")
        #expect(Prices.conversionNote(cheaper) == "£223 at 1.2775, 24 Dec")

        let euros = Prices.edited(old, amount: Decimal(string: "33.5")!, currency: "EUR")
        #expect(euros.usd == nil && euros.exchangeRate == nil)
        #expect(Prices.main(euros) == "€33.50")

        let dollars = Prices.edited(old, amount: 268, currency: "USD")
        #expect(dollars.usd == 268 && Prices.conversionNote(dollars) == nil)
        #expect(Prices.edited(old, amount: 245, currency: "GBP") == old)
    }

    @Test func typedPrices() {
        #expect(Prices.typed("1,299") == 1299)
        #expect(Prices.typed("£33.50") == Decimal(string: "33.5"))
        for bad in ["", "about 20", "-5", "0", "."] { #expect(Prices.typed(bad) == nil) }
    }
}

@Suite struct SortingTests {
    @Test func noPriceStaysLastAndTiesKeepTheirOrder() {
        let items: [(String, Decimal?)] = [("a", 50), ("none1", nil), ("b", 20), ("c", 50), ("none2", nil), ("d", 100)]
        #expect(PriceOrder.lowToHigh.sorted(items) { $0.1 }.map(\.0) == ["b", "a", "c", "d", "none1", "none2"])
        #expect(PriceOrder.highToLow.sorted(items) { $0.1 }.map(\.0) == ["d", "a", "c", "b", "none1", "none2"])
    }
}

@Suite struct WebLinkTests {
    @Test func tidying() {
        #expect(WebLink.tidy(" example.com/a ") == "https://example.com/a")
        #expect(WebLink.tidy("http://example.com") == "http://example.com")
        for bad in ["", "hello", "javascript:alert(1)", "file:///etc/passwd", "two words.com"] { #expect(WebLink.tidy(bad) == nil, "\(bad)") }
    }
}
