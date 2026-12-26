import Foundation
import Testing
@testable import MagpieCore

@Suite struct ProductPageTests {
    let url = URL(string: "https://shop.example/products/boots")!

    @Test func jsonLDInAGraph() {
        let html = """
        <script type="application/ld+json">{"@graph":[{"@type":"WebPage","name":"Shop"},
        {"@type":["Product"],"name":"Mix &amp; Match  boots","brand":{"@type":"Brand","name":"Jocie"},
        "image":["/a.jpg",{"@type":"ImageObject","url":"https://cdn.example/b.jpg"}],
        "offers":{"@type":"Offer","price":"245.00","priceCurrency":"GBP"}}]}</script>
        """
        #expect(ProductPage.read(html: html, url: url) == ProductDetails(
            name: "Mix & Match boots", brand: "Jocie", price: 245, currency: "GBP",
            imageURLs: [URL(string: "https://shop.example/a.jpg")!, URL(string: "https://cdn.example/b.jpg")!]))
    }

    @Test func productGroupTakesPriceAndImageFromAVariant() {
        let html = """
        <SCRIPT type='application/ld+json'>[{"@type":"ProductGroup","name":"Tee","brand":"FM","hasVariant":[
        {"@type":"Product","image":"https://cdn.example/t.jpg","offers":{"priceSpecification":[{"price":40,"priceCurrency":"USD"}]}}]}]</SCRIPT>
        """
        let details = ProductPage.read(html: html, url: url)
        #expect(details.name == "Tee" && details.brand == "FM" && details.price == 40 && details.currency == "USD")
        #expect(details.imageURLs.count == 1)
    }

    @Test func rawLineBreaksInsideStrings() {
        let html = "<script type=\"application/ld+json\">{\"@type\":\"Product\",\"name\":\"A\",\"description\":\"one\ntwo\"}</script>"
        #expect(ProductPage.read(html: html, url: url).name == "A")
    }

    @Test func embeddedShopifyProductIsInCents() {
        let html = """
        <script>Shopify.currency = {"active":"EUR","rate":"1.0"};</script>
        <script type="application/json">{"title":"Other","handle":"other","variants":[{"price":100}]}</script>
        <script type="application/json">{"title":"Boots","handle":"boots","vendor":"J","variants":[{"price":24550}],"images":["//cdn.example/b.jpg"]}</script>
        """
        #expect(ProductPage.read(html: html, url: url) == ProductDetails(
            name: "Boots", brand: "J", price: Decimal(string: "245.5"), currency: "EUR",
            imageURLs: [URL(string: "https://cdn.example/b.jpg")!]))
    }

    /// Seen on real shops: JSON-LD in cents, and JSON-LD in dollars beside a price charged in euros.
    @Test(arguments: ["5200", "52.00"])
    func anotherSourceSettlesScaleAndCurrency(jsonLDPrice: String) {
        let html = """
        <script type="application/ld+json">{"@type":"Product","name":"A","offers":{"price":"\(jsonLDPrice)","priceCurrency":"USD"}}</script>
        <meta property="og:price:amount" content="52,00"><meta property="og:price:currency" content="EUR">
        """
        let details = ProductPage.read(html: html, url: url)
        #expect(details.price == 52 && details.currency == "EUR")
    }

    @Test func aDifferentAmountElsewhereChangesNothing() {
        let html = """
        <script type="application/ld+json">{"@type":"Product","name":"A","offers":{"price":"80","priceCurrency":"USD"}}</script>
        <meta property="og:price:amount" content="52,00"><meta property="og:price:currency" content="EUR">
        """
        let details = ProductPage.read(html: html, url: url)
        #expect(details.price == 80 && details.currency == "USD")
    }

    @Test func shopifyProductEndpoint() {
        let data = Data(#"{"product":{"title":"Boots","vendor":"J","variants":[{"price":"245.00","price_currency":"GBP"}],"images":[{"src":"https://cdn.example/b.jpg"}]}}"#.utf8)
        let details = ProductPage.readShopifyJSON(data, url: url)
        #expect(details.price == 245 && details.currency == "GBP" && details.imageURLs.count == 1)
    }

    /// The lowest price of a range can be for a part, such as a $10 adapter for a $120 set.
    @Test func aStartingPriceIsNotThePrice() {
        func page(high: String, options: String = "") -> ProductDetails {
            ProductPage.read(html: """
            <meta property="og:type" content="product"><meta property="og:title" content="Brewing set">
            <meta property="product:price:amount" content="10.00"><meta property="product:price:currency" content="USD">
            <script type="application/ld+json">{"@type": "Product", "name": "Brewing set", "offers":
            {"@type": "AggregateOffer", "lowPrice": 10.00, "highPrice": \(high), "priceCurrency": "USD"}}</script>\(options)
            """, url: URL(string: "https://shop.example/set")!)
        }
        func options(onSale: Bool) -> String {
            let list = """
            [{"onSale": \(onSale), "priceMoney": {"currency": "USD", "value": "120.00"}, "salePriceMoney": {"currency": "USD", "value": "105.00"}},
            {"onSale": false, "priceMoney": {"currency": "USD", "value": "10.00"}}]
            """
            return "<div class=\"product-variants\" data-variants=\"\(list.replacingOccurrences(of: "\"", with: "&quot;"))\"></div>"
        }
        #expect(page(high: "120.00").price == nil && page(high: "120.00").name == "Brewing set")
        #expect(page(high: "120.00", options: options(onSale: false)).price == 120)
        #expect(page(high: "120.00", options: options(onSale: false)).currency == "USD")
        #expect(page(high: "120.00", options: options(onSale: true)).price == 105)
        // One price for every option isn't a range.
        #expect(page(high: "10.00").price == 10)
    }

    @Test func metaTagsOnlyCountOnProductPages() {
        let product = """
        <meta property="og:type" content="product"><meta property="og:title" content="Boots">
        <meta content="99.00" property="product:price:amount"><meta property="product:price:currency" content="USD">
        """
        #expect(ProductPage.read(html: product, url: url).price == 99)
        #expect(ProductPage.read(html: "<meta property=\"og:title\" content=\"Robot check\">", url: url).isEmpty)
    }

    @Test(arguments: [("59.00", "59"), ("1,299.00", "1299"), ("1.299,00", "1299"), ("€59,00", "59"), ("2,700", "2700"), ("$20", "20")])
    func amounts(input: String, expected: String) {
        #expect(ProductPage.amount(input) == Decimal(string: expected))
    }

    @Test func badInputGivesNothing() {
        for html in ["", "<script type=\"application/ld+json\">{oops</script>", "<script type=\"application/ld+json\">"] {
            #expect(ProductPage.read(html: html, url: url).isEmpty)
        }
        #expect(ProductPage.amount("0.00") == nil)
        #expect(ProductPage.amount("call us") == nil)
    }

    @Test func imageLinksMustBeWebLinks() {
        let html = #"<script type="application/ld+json">{"@type":"Product","name":"A","image":["file:///etc/passwd","javascript:x"]}</script>"#
        #expect(ProductPage.read(html: html, url: url).imageURLs.isEmpty)
    }
}

@Suite struct ImageLinkTests {
    @Test(arguments: [
        ("https://www.crownaffair.com/products/the-towel?x=1", "crownaffair"), ("https://remio.substack.com/p/a", "remio.substack"),
        ("https://www.toa.st/a", "toa"), ("https://shop.example.co.uk", "shop.example"), ("nothing", nil),
    ]) func siteNames(link: String, name: String?) {
        #expect(WebLink.siteName(link) == name)
    }

    @Test func onlyPublicWebLinks() {
        #expect(WebFetcher.publicLink(URL(string: "http://cdn.example.com/a.jpg")!)?.absoluteString == "https://cdn.example.com/a.jpg")
        for bad in ["http://localhost/a.jpg", "http://192.168.1.1/a.jpg", "http://[::1]/a.jpg", "http://printer.local/a.jpg",
                    "https://example.com:8080/a.jpg", "file:///a.jpg", "https://user@example.com/a.jpg", "http://router/a.jpg"] {
            #expect(WebFetcher.publicLink(URL(string: bad)!) == nil, "\(bad)")
        }
    }

    @Test func shopifyPhotosAreFullSizeAndNotRepeated() {
        let urls = ["https://shop.example/cdn/shop/files/a_1200x630_crop_center.jpg?v=1", "https://cdn.shopify.com/s/files/a.jpg?v=1&width=100&crop=top",
                    "https://shop.example/cdn/shop/files/b_grande.png", "https://other.example/c_100x100.jpg"].map { URL(string: $0)! }
        #expect(ProductPage.uniqueImages(urls).map(\.absoluteString) == [
            "https://shop.example/cdn/shop/files/a.jpg?v=1&width=2000",
            "https://shop.example/cdn/shop/files/b.png?width=2000",
            "https://other.example/c_100x100.jpg",
        ])
    }
}
