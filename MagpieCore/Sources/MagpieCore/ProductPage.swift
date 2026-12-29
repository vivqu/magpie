import Foundation

/// Product details a shop publishes for machines to read. All of it is untrusted text.
public struct ProductDetails: Equatable, Sendable {
    public var name: String?
    public var brand: String?
    public var price: Decimal?
    public var currency: String?
    public var imageURLs: [URL] = []

    public init(name: String? = nil, brand: String? = nil, price: Decimal? = nil, currency: String? = nil, imageURLs: [URL] = []) {
        self.name = name
        self.brand = brand
        self.price = price
        self.currency = currency
        self.imageURLs = imageURLs
    }

    public var isEmpty: Bool { name == nil && price == nil && imageURLs.isEmpty }

    /// Fills gaps from another source. A price and its currency always come from the same source.
    func filled(from other: ProductDetails) -> ProductDetails {
        var result = self
        result.name = name ?? other.name
        result.brand = brand ?? other.brand
        if price == nil {
            result.price = other.price
            result.currency = other.currency
        } else if currency == nil, price == other.price {
            result.currency = other.currency
        }
        if imageURLs.isEmpty { result.imageURLs = other.imageURLs }
        return result
    }
}

public enum ProductPage {
    public enum Source: String, CaseIterable, Sendable {
        case jsonLD = "JSON-LD"
        case shopify = "Shopify product JSON"
        case squarespace = "Squarespace options"
        case metaTags = "Meta tags"
    }

    /// Everything found on the page. Earlier sources win.
    public static func read(html: String, url: URL) -> ProductDetails {
        let sources = readBySource(html: html, url: url)
        var result = sources.reduce(ProductDetails()) { $0.filled(from: $1.details) }
        result.imageURLs = uniqueImages(sources.flatMap(\.details.imageURLs))
        // Some shops write JSON-LD prices in cents, or name the shop's home currency beside a converted price.
        // When another source has the same amount, it settles the scale and the currency.
        if sources.first?.source == .jsonLD, let price = result.price {
            let match = sources.dropFirst().map(\.details).first {
                $0.currency != nil && ($0.price == price || $0.price == price / 100)
            }
            if let match { (result.price, result.currency) = (match.price, match.currency) }
        }
        result.name = result.name.map { withoutShop($0, brand: result.brand, url: url) }
        return result
    }

    /// Page titles often end in the shop's name: "Tall Kettle — Harbor" is "Tall Kettle".
    static func withoutShop(_ name: String, brand: String?, url: URL) -> String {
        guard let match = name.wholeMatch(of: /(.+?)\s+[|–—-]\s+([^|–—]+)/) else { return name }
        func letters(_ text: String) -> String { text.lowercased().filter { $0.isLetter || $0.isNumber } }
        let ending = letters(String(match.2))
        let site = (url.host() ?? "").lowercased().split(separator: ".").map { letters(String($0)) }
        return !ending.isEmpty && (site.contains(ending) || brand.map(letters) == ending) ? String(match.1) : name
    }

    /// What each source gives by itself, in order of trust. Sources with nothing are left out.
    public static func readBySource(html: String, url: URL) -> [(source: Source, details: ProductDetails)] {
        let scripts = Self.scripts(in: html)
        var meta = metaTags(html, base: url)
        // A "from" price is often for a part or an accessory, so it's never taken as the item's price.
        if let price = meta.price, startingPrices(scripts).contains(price) { (meta.price, meta.currency) = (nil, nil) }
        return [
            (Source.jsonLD, jsonLD(scripts, base: url)),
            (Source.shopify, shopify(scripts, base: url)),
            (Source.squarespace, squarespace(html)),
            (Source.metaTags, meta),
        ].filter { !$0.1.isEmpty }.map { (source: $0.0, details: $0.1) }
    }

    /// Reads a Shopify `/products/<handle>.json` response.
    public static func readShopifyJSON(_ data: Data, url: URL) -> ProductDetails {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let product = root["product"] as? [String: Any] else { return ProductDetails() }
        return shopifyProduct(product, inCents: false, base: url)
    }

    /// The same photo often appears more than once, in different sizes.
    static func uniqueImages(_ urls: [URL]) -> [URL] {
        var seen: Set<String> = []
        return urls.map(fullSize).filter {
            // Without a file name to go by, compare the whole address.
            seen.insert($0.pathExtension.isEmpty ? $0.absoluteString : $0.lastPathComponent.lowercased()).inserted
        }
    }

    /// Shopify makes smaller and cropped copies on request. This asks for the whole photo, up to 2000 wide.
    static func fullSize(_ url: URL) -> URL {
        guard url.host() == "cdn.shopify.com" || url.path().contains("/cdn/shop/"),
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return url }
        parts.path = parts.path.replacing(/_(\d+x\d*|x\d+|grande|large|medium|small|compact)(_crop_[a-z]+)?(@\dx)?(\.\w+)$/) { $0.4 }
        parts.queryItems = (parts.queryItems ?? []).filter { !["width", "height", "crop"].contains($0.name) }
            + [URLQueryItem(name: "width", value: "2000")]
        return parts.url ?? url
    }

    // MARK: JSON-LD

    private static func jsonLD(_ scripts: [Script], base: URL) -> ProductDetails {
        var products: [[String: Any]] = []
        for script in scripts where script.type.contains("ld+json") {
            guard let root = json(script.body) else { continue }
            collectProducts(root, into: &products, depth: 0)
        }
        // A page can also list other products. Prefer the one with the most filled in; the first wins a tie.
        var best = ProductDetails()
        var bestScore = 0
        for product in products {
            let details = productDetails(product, base: base)
            let score = [details.name != nil, details.price != nil, details.currency != nil, !details.imageURLs.isEmpty]
                .count { $0 }
            if score > bestScore { (best, bestScore) = (details, score) }
        }
        return best
    }

    private static func collectProducts(_ value: Any, into products: inout [[String: Any]], depth: Int) {
        guard depth < 6 else { return }
        if let list = value as? [Any] {
            for entry in list { collectProducts(entry, into: &products, depth: depth + 1) }
        } else if let object = value as? [String: Any] {
            if isType(object, ["Product", "ProductGroup", "IndividualProduct", "ProductModel"]) {
                products.append(object)
            } else {
                for key in ["@graph", "mainEntity", "mainEntityOfPage"] {
                    if let nested = object[key] { collectProducts(nested, into: &products, depth: depth + 1) }
                }
            }
        }
    }

    private static func isType(_ object: [String: Any], _ names: [String]) -> Bool {
        let types = (object["@type"] as? [String]) ?? [object["@type"] as? String].compactMap { $0 }
        return types.contains { type in
            names.contains { type == $0 || type.hasSuffix("/" + $0) || type.hasSuffix(":" + $0) }
        }
    }

    private static func productDetails(_ product: [String: Any], base: URL) -> ProductDetails {
        var details = ProductDetails()
        details.name = text(product["name"])
        details.brand = text(product["brand"]) ?? text(first(product["brand"])?["name"])
        details.imageURLs = images(product["image"], base: base)

        let variants = objects(product["hasVariant"])
        let offers = objects(product["offers"]) + variants.flatMap { objects($0["offers"]) }
        for offer in offers {
            let (price, currency) = self.price(of: offer)
            if let price {
                details.price = price
                details.currency = currency
                break
            }
        }
        if details.imageURLs.isEmpty {
            details.imageURLs = variants.lazy.map { images($0["image"], base: base) }.first { !$0.isEmpty } ?? []
        }
        return details
    }

    private static func price(of offer: [String: Any]) -> (Decimal?, String?) {
        let currency = self.currency(offer["priceCurrency"])
        for key in ["price", "lowPrice"] {
            if let price = amount(offer[key]), key == "price" || !isRange(offer) { return (price, currency) }
        }
        for key in ["priceSpecification", "offers"] {
            for nested in objects(offer[key]) {
                let (price, nestedCurrency) = self.price(of: nested)
                if let price { return (price, nestedCurrency ?? currency) }
            }
        }
        return (nil, nil)
    }

    /// True for an offer that covers options at different prices.
    private static func isRange(_ offer: [String: Any]) -> Bool {
        guard let low = amount(offer["lowPrice"]), let high = amount(offer["highPrice"]) else { return false }
        return high > low
    }

    /// The lowest price of each product whose options cost different amounts.
    private static func startingPrices(_ scripts: [Script]) -> [Decimal] {
        var products: [[String: Any]] = []
        for script in scripts where script.type.contains("ld+json") {
            if let root = json(script.body) { collectProducts(root, into: &products, depth: 0) }
        }
        return products.flatMap { objects($0["offers"]) }.filter(isRange).compactMap { amount($0["lowPrice"]) }
    }

    // MARK: Squarespace

    /// The options are in an attribute. The first is the one the page opens on.
    private static func squarespace(_ html: String) -> ProductDetails {
        var details = ProductDetails()
        guard let match = html.firstMatch(of: /\sdata-variants="([^"]*)"/),
              let option = objects(json(decodeEntities(String(match.1)))).first,
              let money = first(option[option["onSale"] as? Bool == true ? "salePriceMoney" : "priceMoney"]) else { return details }
        details.price = amount(money["value"])
        if details.price != nil { details.currency = currency(money["currency"]) }
        return details
    }

    // MARK: Shopify

    /// Themes embed the product as JSON with prices in cents. Shopify also adds `var meta = {"product": …}`.
    private static func shopify(_ scripts: [Script], base: URL) -> ProductDetails {
        let shopCurrency = scripts.lazy
            .compactMap { $0.body.firstMatch(of: /Shopify\.currency\s*=\s*\{\s*"active"\s*:\s*"([A-Z]{3})"/)?.1 }
            .first.map(String.init)
        guard let shopCurrency else { return ProductDetails() }

        let handle = base.pathComponents.last?.lowercased()
        for script in scripts where script.type == "application/json" {
            guard let root = json(script.body) as? [String: Any] else { continue }
            let product = (root["product"] as? [String: Any]) ?? root
            guard product["title"] is String, product["variants"] is [Any],
                  (product["handle"] as? String)?.lowercased() == handle else { continue }
            var details = shopifyProduct(product, inCents: true, base: base)
            if details.price != nil { details.currency = shopCurrency }
            return details
        }
        for script in scripts {
            guard let match = script.body.firstMatch(of: /var meta = (\{"product":.*\});/),
                  let root = json(String(match.1)) as? [String: Any],
                  let product = root["product"] as? [String: Any] else { continue }
            var details = shopifyProduct(product, inCents: true, base: base)
            if details.price != nil { details.currency = shopCurrency }
            return details
        }
        return ProductDetails()
    }

    private static func shopifyProduct(_ product: [String: Any], inCents: Bool, base: URL) -> ProductDetails {
        var details = ProductDetails()
        details.name = text(product["title"])
        details.brand = text(product["vendor"])
        let variant = objects(product["variants"]).first
        if let price = amount(variant?["price"]) {
            details.price = inCents ? price / 100 : price
            details.currency = currency(variant?["price_currency"])
        }
        details.imageURLs = images(product["images"], base: base)
        return details
    }

    // MARK: Meta tags

    private static func metaTags(_ html: String, base: URL) -> ProductDetails {
        var values: [String: String] = [:]
        for match in html.matches(of: /<meta\s[^>]*>/.ignoresCase()) {
            let attributes = attributes(String(match.0))
            guard let key = (attributes["property"] ?? attributes["name"])?.lowercased(),
                  let content = attributes["content"], !content.isEmpty, values[key] == nil else { continue }
            values[key] = content
        }
        var details = ProductDetails()
        details.price = amount(values["product:price:amount"] ?? values["og:price:amount"])
        if details.price != nil {
            details.currency = currency(values["product:price:currency"] ?? values["og:price:currency"])
        }
        // og:title is on nearly every page, block pages included, so only trust it on a product page.
        if details.price != nil || values["og:type"]?.lowercased().contains("product") == true {
            details.name = text(values["og:title"])
            details.brand = text(values["product:brand"] ?? values["og:brand"])
            details.imageURLs = images(values["og:image:secure_url"] ?? values["og:image"], base: base)
        }
        return details
    }

    // MARK: Pieces

    struct Script { let type: String; let body: String }

    static func scripts(in html: String) -> [Script] {
        html.matches(of: /<script\b([^>]*)>(.*?)<\/script\s*>/.ignoresCase().dotMatchesNewlines()).map { match in
            Script(type: attributes(String(match.1))["type"]?.lowercased() ?? "", body: String(match.2))
        }
    }

    static func attributes(_ tag: String) -> [String: String] {
        var result: [String: String] = [:]
        for match in tag.matches(of: /([a-zA-Z:_-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))/) {
            let value = match.2 ?? match.3 ?? match.4 ?? ""
            result[match.1.lowercased()] = decodeEntities(String(value))
        }
        return result
    }

    /// Some shops leave raw line breaks inside JSON strings, or wrap the JSON in a comment.
    private static func json(_ body: String) -> Any? {
        var text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        for wrapper in ["<!--", "-->", "//<![CDATA[", "//]]>", "<![CDATA[", "]]>"] {
            if text.hasPrefix(wrapper) { text.removeFirst(wrapper.count) }
            if text.hasSuffix(wrapper) { text.removeLast(wrapper.count) }
        }
        if let value = try? JSONSerialization.jsonObject(with: Data(text.utf8)) { return value }
        let cleaned = String(String.UnicodeScalarView(text.unicodeScalars.map { $0.value < 0x20 ? " " : $0 }))
        return try? JSONSerialization.jsonObject(with: Data(cleaned.utf8))
    }

    private static func objects(_ value: Any?) -> [[String: Any]] {
        if let list = value as? [Any] { return list.compactMap { $0 as? [String: Any] } }
        return [value as? [String: Any]].compactMap { $0 }
    }

    private static func first(_ value: Any?) -> [String: Any]? { objects(value).first }

    private static func text(_ value: Any?) -> String? {
        guard let string = value as? String else { return nil }
        let clean = decodeEntities(string).replacing(/\s+/, with: " ").trimmingCharacters(in: .whitespaces)
        return clean.isEmpty ? nil : String(clean.prefix(300))
    }

    private static func currency(_ value: Any?) -> String? {
        guard let code = (value as? String)?.trimmingCharacters(in: .whitespaces).uppercased(),
              code.wholeMatch(of: /[A-Z]{3}/) != nil else { return nil }
        return code
    }

    /// Accepts 59, "59.00", "1,299.00", "1.299,00" and "€59,00". Zero counts as missing.
    static func amount(_ value: Any?) -> Decimal? {
        var text: String
        if let number = value as? NSNumber { text = number.stringValue }
        else if let string = value as? String { text = string }
        else { return nil }
        text = text.filter { $0.isASCII && ($0.isNumber || $0 == "." || $0 == ",") }
        if let comma = text.lastIndex(of: ",") {
            let decimals = text.distance(from: comma, to: text.endIndex) - 1
            if let dot = text.lastIndex(of: "."), dot > comma {
                text.removeAll { $0 == "," }
            } else if decimals == 3 {
                text.removeAll { $0 == "," }
            } else {
                text.removeAll { $0 == "." }
                text = text.replacingOccurrences(of: ",", with: ".")
            }
        }
        guard let amount = Prices.decimal(text), amount > 0 else { return nil }
        return amount
    }

    private static func images(_ value: Any?, base: URL) -> [URL] {
        let candidates: [String]
        if let string = value as? String { candidates = [string] }
        else if let list = value as? [Any] { return list.flatMap { images($0, base: base) } }
        else if let object = value as? [String: Any] {
            candidates = ["url", "contentUrl", "src", "@id"].compactMap { object[$0] as? String }.prefix(1).map { $0 }
        } else { return [] }
        return candidates.compactMap {
            URL(string: decodeEntities($0).trimmingCharacters(in: .whitespacesAndNewlines), relativeTo: base)?.absoluteURL
        }.filter { ["http", "https"].contains($0.scheme?.lowercased()) }
    }

    static func decodeEntities(_ string: String) -> String {
        guard string.contains("&") else { return string }
        let named = ["amp": "&", "quot": "\"", "apos": "'", "lt": "<", "gt": ">", "nbsp": " ",
                     "rsquo": "’", "lsquo": "‘", "rdquo": "”", "ldquo": "“", "ndash": "–", "mdash": "—",
                     "eacute": "é", "egrave": "è", "trade": "™", "reg": "®"]
        return string.replacing(/&(?:#(\d{1,7})|#[xX]([0-9a-fA-F]{1,6})|([a-zA-Z]{2,8}));/) { match in
            if let name = match.3 { return named[String(name)] ?? String(match.0) }
            let code = match.1.flatMap { UInt32($0) } ?? match.2.flatMap { UInt32($0, radix: 16) }
            guard let code, let scalar = Unicode.Scalar(code) else { return String(match.0) }
            return String(Character(scalar))
        }
    }
}
