import Foundation
import Testing
@testable import MagpieCore

@Suite struct CategoriesTests {
    private func page(_ categories: Categories) -> Maggie.Page {
        Maggie.Page(url: URL(string: "https://shop.example/a")!, text: "A page", shipping: "", needsName: false, needsBrand: false, categories: categories)
    }

    private func choices(_ categories: Categories) throws -> [String]? {
        let body = try #require(try JSONSerialization.jsonObject(with: Maggie.body(for: page(categories))) as? [String: Any])
        let format = try #require((body["output_config"] as? [String: Any])?["format"] as? [String: Any])
        let fields = try #require((format["schema"] as? [String: Any])?["properties"] as? [String: Any])
        return ((fields["category"] as? [String: Any])?["anyOf"] as? [[String: Any]])?.first?["enum"] as? [String]
    }

    @Test func theFileReadsBackTheSame() throws {
        #expect(Categories.standard.groups.count == 11)
        #expect(Categories(json: Categories.standard.json) == .standard)
        let odd = Categories([Categories.Group(category: "Odds & \"ends\" / é", types: ["A\\b"]), Categories.Group(category: "Empty")])
        #expect(Categories(json: odd.json) == odd)
        for bad in ["", "{}", "[1]", #"[{"category":"Home"}]"#, #"[{"category":"Home","types":["Lamps"]},]x"#] {
            #expect(Categories(json: Data(bad.utf8)) == nil, "\(bad)")
        }
    }

    @Test func namesAreTidiedAndMerged() {
        let list = Categories([Categories.Group(category: " Garden\n tools ", types: ["Pots", "pots ", ""]), Categories.Group(category: "GARDEN TOOLS", types: ["Seeds"]),
                               Categories.Group(category: "  "), Categories.Group(category: String(repeating: "x", count: 500))])
        #expect(list.groups.map(\.category) == ["Garden tools", String(repeating: "x", count: Categories.longestName)])
        #expect(list.groups[0].types == ["Pots", "Seeds"])
        #expect(list.adding([Categories.Group(category: "garden tools"), Categories.Group(category: "Toys")]).groups.map(\.category).last == "Toys")
        #expect(list.category(named: "GARDEN tools ") == "Garden tools" && list.category(named: "Toys") == nil)
    }

    @Test func maggieIsGivenTheListAndHeldToIt() throws {
        let own = Categories([Categories.Group(category: "Garden", types: ["Pots"]), Categories.Group(category: "Toys")])
        #expect(try choices(own) == ["Garden", "Toys"])
        #expect(try choices(.standard) == Categories.standard.groups.map(\.category))
        #expect(try choices(Categories([])) == nil)
        #expect(Maggie.instructions(for: own).contains("\n- Garden: Pots\n- Toys\n"))

        let answer = Maggie.checked(["category": "garden", "type": "Pots"], page: page(own))
        #expect(answer.category == "Garden" && answer.type == "Pots")
        #expect(Maggie.checked(["category": "Home", "type": "Lamps"], page: page(own)) == Maggie.Answer())
    }

    @Test func rulesAreOnlyThereForWhatsInTheList() {
        let own = Maggie.instructions(for: Categories([Categories.Group(category: "Garden", types: ["Pots"])]))
        for word in ["Misc", "Athletics", "Boots", "Cookbooks", "Books"] {
            #expect(!own.contains(word) && Maggie.instructions(for: .standard).contains(word), "\(word)")
        }
        let books = Maggie.instructions(for: Categories([Categories.Group(category: "Reading", types: ["cookbooks"])]))
        #expect(books.contains("about cooking is cookbooks.") && !books.contains("Any other book"))
    }
}
