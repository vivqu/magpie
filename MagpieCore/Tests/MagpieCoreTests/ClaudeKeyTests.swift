import Foundation
import Testing
@testable import MagpieCore

@Suite struct KeychainStoreTests {
    /// Made-up values, under a service name the app never uses.
    @Test func savesReplacesAndRemoves() throws {
        let store = KeychainStore(service: "com.vivqu.Magpie.tests.\(UUID().uuidString)", account: "test")
        defer { try? store.remove() }

        #expect(try store.exists() == false)
        #expect(try store.read() == nil)
        try store.save("made-up-value")
        #expect(try store.exists())
        #expect(try store.read() == "made-up-value")
        try store.save("another-made-up-value")
        #expect(try store.read() == "another-made-up-value")
        try store.remove()
        #expect(try store.exists() == false)
        try store.remove()
    }
}

@Suite(.serialized) struct ClaudeKeyCheckTests {
    @Test(arguments: [(200, "Valid API key added."), (401, "Claude didn’t accept this key"), (403, "Claude didn’t accept this key"),
                      (429, "Couldn’t reach Claude"), (500, "Couldn’t reach Claude"), (0, "Couldn’t reach Claude")])
    func messages(status: Int, expected: String) async {
        FakeClaude.status = status
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeClaude.self]
        #expect(await ClaudeKeyCheck.check("made-up", configuration: configuration).message == expected)
        #expect(FakeClaude.lastRequest?.url?.absoluteString == "https://api.anthropic.com/v1/models")
        #expect(FakeClaude.lastRequest?.value(forHTTPHeaderField: "x-api-key") == "made-up")
        #expect(FakeClaude.lastRequest?.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01")
    }
}

/// Answers in place of the network. Status 0 stands for no connection.
private final class FakeClaude: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var status = 200
    nonisolated(unsafe) static var lastRequest: URLRequest?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        Self.lastRequest = request
        guard Self.status != 0, let response = HTTPURLResponse(url: request.url!, statusCode: Self.status, httpVersion: nil, headerFields: nil) else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("{}".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
