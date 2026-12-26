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
        #expect(has("pants", "Juni Pant") && has("pant", "Two tuck wide pants") && has("pant", "Korean pantry"))
        #expect(has("dresses", "Silk Slip Dress") && has("dress", "Dresses") && has("boots", "Joan Boot") && has("boxes", "A box"))
        #expect(has("poppies", "Poppy Comb") && has("poppy", "Poppies") && has("tees", "Waffle tee"))
        // A plural is a whole word, not the start of one.
        #expect(!has("pants", "Korean pantry") && !has("rings", "Stringing") && !has("dres", "Dr") && !has("glass", "Glade"))
    }

    @Test func hyphensAccentsAndApostrophesDontMatter() {
        for text in ["Little T-shirt", "Little T shirt", "Little tshirt", "T-shirts"] {
            #expect(has("t-shirt", text) && has("tshirt", text) && has("tshirts", text), "\(text)")
        }
        #expect(has("tshir", "T-shirts") && has("polene", "Polène") && has("l'agence", "L’Agence") && has("lagence", "L’Agence"))
    }

    @Test func aSlipIsForgivenInLongerWords() {
        #expect(typo("neckalce", "Jewel Necklace") && typo("neckal", "Jewel Necklace") && typo("earings", "Fulani earrings"))
        #expect(typo("umbrela", "Umbrella") && typo("headfones", "headphones") && typo("scraf", "Winter Scarf"))
        #expect(!typo("tee", "The tea") && !typo("sofa", "Lil softie") && !typo("eckalce", "Necklace") && !typo("necabcde", "Necklace"))
        #expect(!has("tee", "The tea") && !typo("14k18", "14k19"))
    }

    @Test func theMatchedWordsAreFound() {
        #expect(bold("pants", "Juni Pant, two pants") == ["Pant", "pants"] && bold("pant", "Korean pantry") == ["pant"])
        #expect(bold("neckalce", "A gold necklace") == ["necklace"] && bold("tshirt", "One T-shirt") == ["T-shirt"])
        #expect(bold("gold rings", "Gold ring set in gold") == ["Gold", "ring", "gold"] && bold("&", "This & that") == ["&"])
    }
}
