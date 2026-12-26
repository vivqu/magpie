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
}
