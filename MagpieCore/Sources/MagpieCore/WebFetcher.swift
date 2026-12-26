import Foundation

/// Plain requests to shops. Everything that comes back is untrusted.
public struct WebFetcher: Sendable {
    public struct Page: Codable, Sendable {
        public var status: Int?
        public var finalURL: String?
        public var error: String?
        public var html = ""

        public init(status: Int? = nil, finalURL: String? = nil, error: String? = nil, html: String = "") {
            self.status = status
            self.finalURL = finalURL
            self.error = error
            self.html = html
        }

        public var isOK: Bool { status.map { (200..<300).contains($0) } ?? false }
    }

    static let maximumImageBytes = 30_000_000
    private let session: URLSession

    public init(configuration: URLSessionConfiguration = .ephemeral) {
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 45
        configuration.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (compatible; ProductPageReader/1.0)",
            "Accept-Language": "en",
        ]
        session = URLSession(configuration: configuration)
    }

    /// A page with no status means the shop was never reached.
    public func page(_ url: URL) async -> Page {
        var request = URLRequest(url: url)
        request.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await session.data(for: request)
            return Page(status: (response as? HTTPURLResponse)?.statusCode, finalURL: response.url?.absoluteString,
                        html: String(decoding: data.prefix(10_000_000), as: UTF8.self))
        } catch {
            return Page(error: (error as? URLError)?.localizedDescription ?? "Request failed")
        }
    }

    /// The caller still has to check that the data is an image.
    public func image(_ url: URL) async -> Data? {
        guard let url = Self.publicLink(url) else { return nil }
        var request = URLRequest(url: url)
        request.setValue("image/jpeg,image/png,image/webp,image/*;q=0.8", forHTTPHeaderField: "Accept")
        guard let (file, response) = try? await session.download(for: request) else { return nil }
        defer { try? FileManager.default.removeItem(at: file) }
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= Self.maximumImageBytes
        else { return nil }
        return try? Data(contentsOf: file)
    }

    /// A page chooses its own image links, so one could point at a device on the home network. Only ordinary
    /// web addresses are allowed, and always over https.
    public static func publicLink(_ url: URL) -> URL? {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: true),
              ["http", "https"].contains(parts.scheme?.lowercased()),
              let host = parts.host?.lowercased(), host.contains("."), !host.contains(":"),
              let ending = host.split(separator: ".").last, ending.contains(where: \.isLetter), !ending.hasPrefix("0x"),
              !["local", "localhost", "internal", "lan", "home", "arpa"].contains(String(ending)),
              parts.user == nil, parts.port == nil || parts.port == 443 || parts.port == 80
        else { return nil }
        parts.scheme = "https"
        parts.port = nil
        return parts.url
    }
}
