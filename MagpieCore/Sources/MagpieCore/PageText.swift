import Foundation
import NaturalLanguage

/// The readable words on a shop's page, trimmed to what's useful for describing the item.
public enum PageText {
    static let productLimit = 6_000
    static let shippingLimit = 6_000

    /// The title, the shop's summary, and the main text.
    public static func product(_ html: String) -> String {
        let title = first(#"<title[^>]*>(.*?)</title>"#, in: html).map(plain)
        let summary = metaDescription(html)
        let photos = photoDescriptions(html)
        let head = [title.map { "Title: \($0)" }, summary.map { "Summary: \($0)" }, photos.map { "Photos: \($0)" }].compactMap { $0 }
        return clipped((head + lines(mainPart(html))).joined(separator: "\n"), to: productLimit)
    }

    /// What the shop wrote about its photos for people who can't see them. It often says plainly what the thing is.
    private static func photoDescriptions(_ html: String) -> String? {
        var seen: [String] = []
        for match in matches(#"<img\s[^>]*>"#, in: mainPart(html)) where seen.count < 5 {
            guard let alt = ProductPage.attributes(match[0])["alt"].map(plain), (15...200).contains(alt.count), !seen.contains(alt) else { continue }
            seen.append(alt)
        }
        return seen.isEmpty ? nil : seen.joined(separator: " / ")
    }

    /// A page that answers with a puzzle or a refusal in place of the product.
    static func isRobotCheck(_ html: String) -> Bool {
        let text = lines(html).joined(separator: " ")
        guard text.count < 1_500 else { return false }
        return (text + " " + (first(#"<title[^>]*>(.*?)</title>"#, in: html) ?? "")).contains(
            /captcha|are you (a )?(robot|human)|not a robot|(verify|confirm) (that )?you(’|'| a)re (a )?human|access denied|unusual traffic|just a moment|enable javascript and cookies|request (was |has been )?blocked/
                .ignoresCase())
    }

    /// Shops often mislabel their language, so the words count too.
    static func isForeign(_ html: String) -> Bool {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(product(html))
        guard let guess = recognizer.languageHypotheses(withMaximum: 1).first else { return false }
        let declared = first(#"<html\b[^>]*?\slang\s*=\s*["']?([a-z]{2})"#, in: html)?.lowercased()
        return switch declared {
        case "en": guess.key != .english && guess.value > 0.95
        case nil: guess.key != .english && guess.value > 0.8
        default: guess.key != .english || guess.value < 0.9
        }
    }

    /// What this page says about where the brand is from, wherever it is on the page.
    static func originLines(_ html: String) -> String {
        let matching = lines(html).filter { line in
            line.count > 12 && line.count < 500 && line.contains(
                /\b(british|english|scottish|welsh|european|french|german|italian|spanish|portuguese|dutch|belgian|danish|swedish|norwegian|finnish|swiss|austrian|irish|(based|founded|established|registered|headquartered|designed|born|studio|atelier) in)\b/
                    .ignoresCase())
        }
        return clipped(matching.joined(separator: "\n"), to: 800)
    }

    /// What this page itself says about shipping, wherever it is on the page.
    public static func shippingLines(_ html: String) -> String {
        let matching = lines(html).filter { line in
            line.count > 12 && line.count < 500
                && line.contains(/\b(ship|ships|shipping|deliver|delivers|delivery|duties|customs|worldwide|international)\b/.ignoresCase())
        }
        return clipped(matching.joined(separator: "\n"), to: 1_500)
    }

    /// The text of the shop's own shipping page.
    public static func shippingPage(_ html: String) -> String {
        clipped(lines(mainPart(html)).joined(separator: "\n"), to: shippingLimit)
    }

    /// The shop's shipping page, if this page links to one. Always on the same site as the page.
    public static func shippingLink(in html: String, page: URL) -> URL? {
        var best: (url: URL, score: Int)?
        for match in matches(#"<a\s([^>]*)>(.*?)</a>"#, in: html) {
            guard let href = ProductPage.attributes(match[1])["href"],
                  let url = URL(string: href.trimmingCharacters(in: .whitespaces), relativeTo: page)?.absoluteURL,
                  let link = WebFetcher.publicLink(url), site(link) == site(page) else { continue }
            let path = link.path().lowercased()
            let words = plain(match[2]).lowercased()
            // A product can have "shipping" in its name, so the link has to look like a help page.
            guard !path.contains("/products/"), !path.contains("/cart"), !path.contains("/account") else { continue }
            var score = 0
            if path.contains("shipping") { score += 3 }
            if path.contains("delivery") { score += 2 }
            if words.contains("shipping") || words.contains("delivery") { score += 2 }
            if score > 0, path.contains("international") { score += 1 }
            if score > best?.score ?? 0 { best = (link, score) }
        }
        if best == nil, html.contains("cdn.shopify.com") || html.contains("/cdn/shop/") {
            return WebFetcher.publicLink(URL(string: "/policies/shipping-policy", relativeTo: page)?.absoluteURL ?? page)
        }
        return best?.url
    }

    // MARK: Pieces

    /// "www.shop.com" and "shop.com" are the same site, and so is "help.shop.com".
    private static func site(_ url: URL) -> String {
        let parts = (url.host() ?? "").lowercased().split(separator: ".")
        // Keeps three parts for endings such as .co.uk.
        let isLongEnding = parts.count > 2 && parts[parts.count - 2].count <= 3 && parts[parts.count - 1].count == 2
        return parts.suffix(isLongEnding ? 3 : 2).joined(separator: ".")
    }

    private static func mainPart(_ html: String) -> String {
        if let main = first(#"<main\b[^>]*>(.*)</main>"#, in: html), lines(main).joined().count > 300 { return main }
        return replace(#"<(nav|header|footer)\b.*?</\1\s*>"#, in: html, with: " ")
    }

    /// One line for each block of text, each only once.
    static func lines(_ html: String) -> [String] {
        var text = replace(#"<!--.*?-->"#, in: html, with: " ")
        text = replace(#"<(script|style|noscript|svg|template|iframe|select|head)\b.*?</\1\s*>"#, in: text, with: " ")
        text = replace(#"</?(p|div|li|ul|ol|br|h[1-6]|tr|td|th|table|section|article|details|summary|button|label|dt|dd|option|a)\b[^>]*>"#, in: text, with: "\n")
        text = ProductPage.decodeEntities(replace(#"<[^>]+>"#, in: text, with: " "))
        var seen: Set<String> = []
        return text.split(whereSeparator: \.isNewline).compactMap { line in
            let clean = line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return clean.count > 1 && seen.insert(clean).inserted ? clean : nil
        }
    }

    private static func plain(_ html: String) -> String { lines(html).joined(separator: " ") }

    private static func metaDescription(_ html: String) -> String? {
        for match in matches(#"<meta\s[^>]*>"#, in: html) {
            let attributes = ProductPage.attributes(match[0])
            if ["description", "og:description"].contains(attributes["name"]?.lowercased() ?? attributes["property"]?.lowercased() ?? ""),
               let content = attributes["content"], !content.isEmpty { return String(content.prefix(1_000)) }
        }
        return nil
    }

    private static func clipped(_ text: String, to limit: Int) -> String { String(text.prefix(limit)) }

    // NSRegularExpression, because pages run to several megabytes and it's much faster than Regex on them.
    private static func expression(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators])
    }

    private static func replace(_ pattern: String, in text: String, with replacement: String) -> String {
        expression(pattern).stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: replacement)
    }

    private static func matches(_ pattern: String, in text: String) -> [[String]] {
        expression(pattern).matches(in: text, range: NSRange(text.startIndex..., in: text)).map { match in
            (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
        }
    }

    private static func first(_ pattern: String, in text: String) -> String? {
        guard let match = expression(pattern).firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }
}
