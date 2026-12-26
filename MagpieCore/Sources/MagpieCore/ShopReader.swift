import Foundation

/// Everything needed to turn a link into a filled-in form. Each part can be swapped out in tests.
public struct ShopReader: Sendable {
    public struct Product: Sendable {
        public var details = ProductDetails()
        public var price: PriceDetails?
        /// Where the link ended up, which can differ from the one pasted.
        public var link: URL
        var html = ""

        public init(link: URL) { self.link = link }
    }

    public var page: @Sendable (URL) async -> WebFetcher.Page
    public var image: @Sendable (URL) async -> Data?
    public var rate: @Sendable (String) async -> ExchangeRate?
    /// Nil when Vivian has switched off sending pages to Claude.
    public var ask: @Sendable (Maggie.Page) async -> Result<Maggie.Answer, Maggie.Problem>?

    public init(
        page: @escaping @Sendable (URL) async -> WebFetcher.Page, image: @escaping @Sendable (URL) async -> Data?,
        rate: @escaping @Sendable (String) async -> ExchangeRate?,
        ask: @escaping @Sendable (Maggie.Page) async -> Result<Maggie.Answer, Maggie.Problem>?
    ) {
        self.page = page
        self.image = image
        self.rate = rate
        self.ask = ask
    }

    /// Uses the real shops and exchange rates.
    public init(ask: @escaping @Sendable (Maggie.Page) async -> Result<Maggie.Answer, Maggie.Problem>?) {
        let web = WebFetcher()
        let rates = ExchangeRates()
        self.init(page: { await web.page($0) }, image: { await web.image($0) }, rate: { await rates.latest(from: $0) }, ask: ask)
    }

    /// First, the page's own product data. An empty result means the page couldn't be read.
    @concurrent public func product(at url: URL) async -> Product {
        let page = await page(url)
        var product = Product(link: page.finalURL.flatMap { URL(string: $0) } ?? url)
        guard page.isOK else { return product }
        product.html = page.html
        product.details = ProductPage.read(html: page.html, url: product.link)
        // A price in an unnamed currency can't be trusted, so it's left for Vivian.
        if let amount = product.details.price, let currency = product.details.currency {
            product.price = PriceDetails(originalAmount: amount, originalCurrency: currency, usd: currency == "USD" ? amount : nil)
            if currency != "USD" { product.price = product.price?.converted(at: await rate(currency)) }
        }
        return product
    }

    /// Then Maggie, for what the page's data leaves out. Nil when there's nothing to read, or Maggie is switched off.
    @concurrent public func fillIn(_ product: Product) async -> Result<Maggie.Answer, Maggie.Problem>? {
        let text = PageText.product(product.html)
        // Shorter than this is an error or a robot check, not a product.
        guard text.count >= 200 else { return nil }
        var shipping = PageText.shippingLines(product.html)
        if let link = PageText.shippingLink(in: product.html, page: product.link) {
            let page = await page(link)
            if page.isOK { shipping += "\n" + PageText.shippingPage(page.html) }
        }
        return await ask(Maggie.Page(url: product.link, text: text, shipping: shipping,
                                     needsName: product.details.name == nil, needsBrand: product.details.brand == nil))
    }
}
