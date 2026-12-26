import Foundation

public enum WebLink {
    /// Tidies a link Vivian typed or pasted. Adds https:// when it's missing. Nil when it isn't a web link.
    public static func tidy(_ text: String) -> String? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.contains("://") { text = "https://" + text }
        guard let url = URL(string: text), ["http", "https"].contains(url.scheme?.lowercased()),
              let host = url.host(), host.contains("."), !host.contains(" ") else { return nil }
        return text
    }

    /// What a site is called in its address: "crownaffair" for www.crownaffair.com, and "remio.substack" for remio.substack.com.
    public static func siteName(_ link: String) -> String? {
        guard let link = tidy(link), let host = URL(string: link)?.host()?.lowercased() else { return nil }
        var parts = host.split(separator: ".")
        if parts.first == "www" { parts.removeFirst() }
        if parts.count > 1 { parts.removeLast() }
        // Such as .co.uk and .com.au.
        if parts.count > 1, let last = parts.last, ["co", "com"].contains(last) { parts.removeLast() }
        return parts.isEmpty ? nil : parts.joined(separator: ".")
    }

    /// The same for two links to one product, whatever page or campaign they came from.
    public static func sameProductKey(_ link: String) -> String? {
        guard let link = tidy(link), let parts = URLComponents(string: link), let host = parts.host?.lowercased() else { return nil }
        let site = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        var path = parts.path.lowercased()
        while path.hasSuffix("/") { path.removeLast() }
        if site.contains("amazon."), let id = path.firstMatch(of: /\/(?:dp|gp\/product|gp\/aw\/d)\/([a-z0-9]{10})/)?.1 {
            return "\(site)/dp/\(id)"
        }
        // Shopify shows one product under every collection it's in, and its query only picks a size or color.
        if let product = path.firstMatch(of: /\/products\/[^\/]+$/)?.0 { return site + product }
        let tracking = /(utm_.*|gclid|gbraid|wbraid|fbclid|msclkid|mc_.*|_.*|ref|ref_|source|srsltid|campaign.*|cmp|cid|aff.*|irclickid|tag)/
        let query = (parts.queryItems ?? []).filter { $0.name.lowercased().wholeMatch(of: tracking) == nil }
            .map { "\($0.name.lowercased())=\($0.value ?? "")" }.sorted()
        return site + path + (query.isEmpty ? "" : "?" + query.joined(separator: "&"))
    }
}
