import MagpieCore
import SwiftData
import Testing
@testable import Magpie

@MainActor @Suite struct CollectionSearchTests {
    let container: ModelContainer
    let items: [Item]

    init() throws {
        container = try Storage.open(inMemory: true)
        items = [
            Item(position: 0, name: "Pendant", brand: "Catbird", category: "Jewelry", type: "Necklaces"),
            Item(position: 1, name: "Eole hoops", brand: "Polène", category: "Jewelry", type: "Earrings"),
            Item(position: 2, name: "Gold lamp", brand: "Hay", category: "Home", type: "Lamps"),
            Item(position: 3, name: "Silk slip dress", brand: "L’Agence", category: "Clothes", type: "Dresses"),
            Item(position: 4, name: "Bowl", brand: "Gold & Co", category: "Home", type: "Kitchen"),
        ]
        items[0].details = "A small round locket that hangs on a very fine chain, made of 14k gold in New York."
        items[3].notes = "Wait for a sale\nin January"
        items[3].buyIn = .uk
        items[4].url = "https://www.goodhood.com/products/bowl"
        items[4].recommendedBy = "Maya"
        items.forEach(container.mainContext.insert)
    }

    private func names(_ text: String) -> [String] { CollectionSearch.results(for: text, in: items).map(\.item.name) }
    private func note(_ text: String) -> CollectionSearch.Note? { CollectionSearch.results(for: text, in: items).first?.note }

    @Test func nothingTypedShowsEverything() {
        #expect(names("") == items.map(\.name) && names("  \n") == items.map(\.name))
        #expect(names("sofa").isEmpty)
    }

    @Test func caseAccentsAndApostrophesDontMatter() {
        #expect(names("polene") == ["Eole hoops"] && names("POLÈNE") == ["Eole hoops"] && names("l'agence") == ["Silk slip dress"])
    }

    @Test func everyWordHasToMatchSomewhere() {
        #expect(names("polene ring") == ["Eole hoops"] && names("silk sale") == ["Silk slip dress"])
        #expect(names("polene silk").isEmpty)
    }

    @Test func titlesComeFirstThenBrandAndTypeThenTheRest() {
        #expect(names("gold") == ["Gold lamp", "Bowl", "Pendant"])
        // The same group keeps the collection's order.
        #expect(names("jewelry") == ["Pendant", "Eole hoops"])
    }

    @Test func everyFieldIsSearchedButNotPricesOrAddresses() {
        #expect(names("maya") == ["Bowl"] && names("goodhood") == ["Bowl"] && names("january") == ["Silk slip dress"])
        #expect(names("uk") == ["Silk slip dress"] && names("anywhere").isEmpty)
        #expect(names("products").isEmpty && names("https").isEmpty && names("com").isEmpty)
    }

    @Test func theLineSaysWhereAHiddenMatchIs() throws {
        #expect(note("silk") == nil && note("polene") == nil && note("") == nil)
        let type = try #require(note("earr"))
        #expect(type.label == "Type" && type.text == "Earrings" && type.matches.map { String(type.text[$0]) } == ["Earr"])
        #expect(note("silk january")?.label == "Notes" && note("silk january")?.text == "Wait for a sale in January")
        let long = try #require(CollectionSearch.results(for: "14K gold", in: items).first?.note)
        #expect(long.label == "Description" && long.text.hasPrefix("…") && long.matches.map { String(long.text[$0]) } == ["14k", "gold"])
        #expect(long.text.distance(from: long.text.startIndex, to: long.matches[0].lowerBound) <= 25)
        #expect(String(long.styled.characters).hasPrefix("Description: …"))
    }

    @Test func pantsAndPantFindTheSame() {
        let items = [("Juni Pant", "Trousers"), ("Two tuck wide pants", "Trousers"), ("Sperro Wool Tailored Pant in Black", "Trousers"), ("Joan Boot", "Boots")]
            .enumerated().map { Item(position: $0, name: $1.0, category: "Clothes", type: $1.1) }
        for text in ["pants", "pant"] { #expect(CollectionSearch.results(for: text, in: items).map(\.item.name) == items.prefix(3).map(\.name)) }
        #expect(CollectionSearch.results(for: "black pants", in: items).map(\.item.name) == ["Sperro Wool Tailored Pant in Black"])
        #expect(ItemSearch.matches("pants", in: items, leavingOut: []).count == 3 && ItemSearch.matches("trousrs", in: items, leavingOut: []).count == 3)
    }

    @Test func aSlipOnlyCountsWhenTheWordIsNowhere() throws {
        #expect(names("pendnat") == ["Pendant"] && names("neckalce") == ["Pendant"] && names("silk dres") == ["Silk slip dress"])
        // A real word that nothing has.
        #expect(names("bowls") == ["Bowl"] && names("bowel").isEmpty && names("drums").isEmpty)
        let slip = try #require(note("lockket"))
        #expect(slip.label == "Description" && slip.matches.map { String(slip.text[$0]) } == ["locket"])
    }

    @Test func itKeepsUpWithTyping() {
        let many = (0..<2_000).map {
            let item = Item(position: $0, name: "Thing \($0)", brand: "Brand \($0 % 90)", category: "Home", type: "Things")
            item.details = "Number \($0), a folding two-section one with a steel frame, recycled canopy and natural bamboo handle."
            return item
        }
        _ = CollectionSearch.results(for: "b", in: many)
        for text in ["brand 7", "things", "hanndle"] {
            let time = ContinuousClock().measure { #expect(CollectionSearch.results(for: text, in: many).count > 20) }
            #expect(time < .milliseconds(300), "\(time)")
        }
    }
}
