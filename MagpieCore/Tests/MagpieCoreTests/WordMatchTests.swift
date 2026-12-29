import Testing
@testable import MagpieCore

@Suite struct WordMatchTests {
    private func has(_ word: String, _ text: String) -> Bool { SearchText(text).has(SearchWord(word)) }
    private func typo(_ word: String, _ text: String) -> Bool { SearchText(text).keys.contains(where: SearchWord(word).isSlip) }
    private func bold(_ typed: String, _ text: String) -> [String] {
        let characters = Array(text)
        return SearchText(text).places(of: SearchWord.words(in: typed)).map { String(characters[$0]) }
    }

    @Test func singularsAndPluralsAreTheSame() {
        #expect(has("pants", "Linen Pant") && has("pant", "Blue wide pants") && has("pant", "Korean pantry"))
        #expect(has("dresses", "Silk Wrap Dress") && has("dress", "Dresses") && has("boots", "Tall Boot") && has("boxes", "A box"))
        #expect(has("poppies", "Poppy Comb") && has("poppy", "Poppies") && has("tees", "Cotton tee"))
        // A plural is a whole word, not the start of one.
        #expect(!has("pants", "Korean pantry") && !has("rings", "Stringing") && !has("dres", "Dr") && !has("glass", "Glade"))
    }

    @Test func hyphensAccentsAndApostrophesDontMatter() {
        for text in ["Striped T-shirt", "Striped T shirt", "Striped tshirt", "T-shirts"] {
            #expect(has("t-shirt", text) && has("tshirt", text) && has("tshirts", text), "\(text)")
        }
        #expect(has("tshir", "T-shirts") && has("arlene", "Arlène") && has("l'atelier", "L’Atelier") && has("latelier", "L’Atelier"))
    }

    @Test func aSlipIsForgivenInLongerWords() {
        #expect(typo("neckalce", "Bead Necklace") && typo("neckal", "Bead Necklace") && typo("earings", "Small earrings"))
        #expect(typo("umbrela", "Umbrella") && typo("headfones", "headphones") && typo("scraf", "Winter Scarf"))
        #expect(!typo("tee", "The tea") && !typo("sofa", "Big softie") && !typo("eckalce", "Necklace") && !typo("necabcde", "Necklace"))
        #expect(!has("tee", "The tea") && !typo("14k18", "14k19"))
    }

    @Test func theMatchedWordsAreFound() {
        #expect(bold("pants", "Linen Pant, two pants") == ["Pant", "pants"] && bold("pant", "Korean pantry") == ["pant"])
        #expect(bold("neckalce", "A gold necklace") == ["necklace"] && bold("tshirt", "One T-shirt") == ["T-shirt"])
        #expect(bold("gold rings", "Gold ring set in gold") == ["Gold", "ring", "gold"] && bold("&", "This & that") == ["&"])
    }
}
