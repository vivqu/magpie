import Foundation

/// Asks OpenAI for a photo without its background. One photo at a time, and only when Vivian clicks.
public struct BackgroundRemover: Sendable {
    public enum Problem: Error, Equatable, Sendable {
        case noKey, keyNotAccepted, noCredit, spendingLimit, notVerified, refused, offline, noAnswer, busy, unclean, failed

        public var message: String {
            let rest = "The photo is as it was."
            return switch self {
            case .noKey: "Removing backgrounds needs an OpenAI API key, which you can add in Settings."
            case .keyNotAccepted: "OpenAI didn’t accept your API key. Check it in Settings. \(rest)"
            case .noCredit: "Your OpenAI account is out of credit. \(rest)"
            case .spendingLimit: "Your OpenAI account has reached its spending limit. \(rest)"
            case .notVerified: "OpenAI wants your organization verified before it edits images. You can do that in your OpenAI settings. \(rest)"
            case .refused: "OpenAI’s safety check declined this photo. \(rest)"
            case .offline: "Couldn’t reach OpenAI. \(rest)"
            case .noAnswer: "OpenAI didn’t finish in time, and may still charge for it. \(rest)"
            case .busy: "OpenAI is busy right now. \(rest)"
            case .unclean: "The background didn’t come off cleanly. \(rest)"
            case .failed: "Couldn’t remove the background. \(rest)"
            }
        }
    }

    public struct Size: Equatable, Sendable {
        public let width, height: Int
    }

    static let model = "gpt-image-2.6-sunburst"

    static let prompt = """
        Extract the product from this photo onto a fully transparent background. Remove only the background, including \
        any shadow, reflection, surface, backdrop and scenery. Leave a crisp, clean silhouette with no halo, fringe or \
        outline, and make gaps inside the product transparent too. Don't draw a checkerboard.
        Keep the product exactly as it is: the same shape, proportions, colors, materials, texture, stitching, labels \
        and lettering, at the same size, angle and position in the frame. Don't restyle, retouch, relight, complete or \
        add anything.
        If a person is wearing or holding the product, keep the person exactly as they are and remove only what's behind them.
        """

    private let session: URLSession

    /// `patience` is how many seconds to wait for the picture.
    public init(configuration: URLSessionConfiguration = .ephemeral, patience: TimeInterval = 240) {
        configuration.timeoutIntervalForRequest = patience
        configuration.timeoutIntervalForResource = patience
        session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }

    /// The size to send a photo at and get it back: its own shape, about 1536 on the long side, and no larger than it
    /// is unless OpenAI wouldn't take it. Sides are multiples of 16, at most 3 to 1, with at least 655,360 pixels.
    public static func size(width: Int, height: Int) -> Size {
        var (w, h) = (Double(max(width, 1)), Double(max(height, 1)))
        let shape = min(max(w / h, 1.0 / 3), 3)
        // Room is added beside a photo that's longer than 3 to 1.
        if w / h > shape { h = w / shape } else { w = h * shape }
        let scale = max(min(1536 / max(w, h), 1), (655_360 / (w * h)).squareRoot())
        (w, h) = (w * scale, h * scale)
        func sides(_ rule: FloatingPointRoundingRule) -> Size {
            Size(width: Int((w / 16).rounded(rule)) * 16, height: Int((h / 16).rounded(rule)) * 16)
        }
        func isTaken(_ size: Size) -> Bool {
            size.width * size.height >= 655_360 && size.width <= size.height * 3 && size.height <= size.width * 3
        }
        for size in [sides(.toNearestOrAwayFromZero), sides(.up)] where isTaken(size) { return size }
        // Rounding made it a little longer than 3 to 1.
        let up = sides(.up)
        return w > h ? Size(width: up.width, height: up.height + 16) : Size(width: up.width + 16, height: up.height)
    }

    /// `png` is all that's sent, with the same instructions every time. It has to be `size` already.
    /// Never asks twice, because each try is charged.
    public func remove(from png: Data, size: Size, key: String) async -> (Result<Data, Problem>, ImageUsage) {
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/images/edits")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.body(for: png, size: size)
        do {
            // An error itself is dropped, so nothing about the request can end up in a message.
            let (data, response) = try await session.data(for: request)
            return Self.result(in: data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch {
            let didSend = [.timedOut, .networkConnectionLost].contains((error as? URLError)?.code)
            return (.failure(didSend ? .noAnswer : .offline), ImageUsage())
        }
    }

    static func body(for png: Data, size: Size) -> Data {
        let body: [String: Any] = [
            "model": model, "prompt": prompt, "images": [["image_url": "data:image/png;base64,\(png.base64EncodedString())"]],
            "background": "transparent", "output_format": "png", "quality": "medium", "size": "\(size.width)x\(size.height)",
            "n": 1, "store": false,
        ]
        return (try? JSONSerialization.data(withJSONObject: body, options: .sortedKeys)) ?? Data()
    }

    static func result(in data: Data, status: Int) -> (Result<Data, Problem>, ImageUsage) {
        let reply = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard status == 200 else { return (.failure(problem(in: reply["error"] as? [String: Any] ?? [:], status: status)), ImageUsage()) }
        // Counted even when the picture can't be used, because it's still billed.
        let usage = ImageUsage(reply["usage"] as? [String: Any] ?? [:])
        let first = (reply["data"] as? [[String: Any]])?.first
        guard let text = first?["b64_json"] as? String, let picture = Data(base64Encoded: text) else { return (.failure(.failed), usage) }
        return (.success(picture), usage)
    }

    /// OpenAI's own wording is only looked at, never shown.
    private static func problem(in error: [String: Any], status: Int) -> Problem {
        let names = [error["code"], error["type"]].compactMap { $0 as? String }
        func has(_ text: String) -> Bool { names.contains { $0.contains(text) } }
        if has("moderation") || has("content_policy") || has("safety") { return .refused }
        if has("credit_balance") || has("insufficient_quota") { return .noCredit }
        if has("limit_exceeded") && !has("rate_limit") || has("hard_limit") { return .spendingLimit }
        if status != 401, (error["message"] as? String)?.localizedCaseInsensitiveContains("verif") == true { return .notVerified }
        return switch status {
        case 401: .keyNotAccepted
        case 429, 500...: .busy
        default: .failed
        }
    }
}

/// Asks OpenAI for its list of models, which makes nothing and so isn't charged, to see whether a key works.
public enum OpenAIKeyCheck {
    public static func message(for key: String) async -> String { await message(for: key, configuration: .ephemeral) }

    static func message(for key: String, configuration: URLSessionConfiguration) async -> String {
        configuration.timeoutIntervalForRequest = 15
        let session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/models")!)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        // The error is dropped on purpose, so nothing about the request can end up in a message.
        guard let (_, response) = try? await session.data(for: request) else { return "Couldn’t reach OpenAI" }
        return switch (response as? HTTPURLResponse)?.statusCode {
        case 200: "Valid API key added."
        case 401: "OpenAI didn’t accept this key"
        // A key can be limited to some things, and still be able to edit images.
        case 403: "Key saved. It isn’t allowed to list models, so it couldn’t be checked."
        default: "Couldn’t reach OpenAI"
        }
    }
}
