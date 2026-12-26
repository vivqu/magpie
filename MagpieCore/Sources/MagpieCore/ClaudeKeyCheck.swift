import Foundation

/// Asks the Claude API for its list of models, which is free, to see whether a key works.
public enum ClaudeKeyCheck {
    public enum Outcome: Sendable {
        case works, notAccepted, unreachable

        public var message: String {
            switch self {
            case .works: "Valid API key added."
            case .notAccepted: "Claude didn’t accept this key"
            case .unreachable: "Couldn’t reach Claude"
            }
        }
    }

    public static func check(_ key: String) async -> Outcome {
        await check(key, configuration: .ephemeral)
    }

    static func check(_ key: String, configuration: URLSessionConfiguration) async -> Outcome {
        configuration.timeoutIntervalForRequest = 15
        let session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/models")!)
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        // The error is dropped on purpose, so nothing about the request can end up in a message.
        guard let (_, response) = try? await session.data(for: request) else { return .unreachable }
        return switch (response as? HTTPURLResponse)?.statusCode {
        case 200: .works
        case 401, 403: .notAccepted
        default: .unreachable
        }
    }

    /// A redirect would carry the key to another address, so none are followed.
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }
}
