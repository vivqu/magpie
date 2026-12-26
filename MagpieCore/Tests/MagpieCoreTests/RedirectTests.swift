import Foundation
import Testing
@testable import MagpieCore

/// Goes through URLSession with a made-up shop in place of the network.
@Suite(.serialized, .timeLimit(.minutes(1))) struct RedirectTests {
    private func fetcher(_ redirects: [String: String]) -> WebFetcher {
        RedirectingShop.redirects = redirects
        RedirectingShop.asked = []
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RedirectingShop.self]
        return WebFetcher(configuration: configuration)
    }

    @Test(arguments: [
        "http://192.168.1.1/admin", "http://10.0.0.5/", "http://127.0.0.1/", "https://localhost/", "http://169.254.169.254/latest", "http://[::1]/",
        "http://[fe80::1]/", "http://printer.local/", "http://router/", "https://shop.example:8080/", "ftp://shop.example/a",
    ]) func aRedirectToAPrivateAddressIsNotFollowed(target: String) async {
        let first = "https://shop.example/a", second = "https://www.shop.example/a"
        // On the first hop, and after one that's fine.
        for (redirects, asked) in [([first: target], [first]), ([first: second, second: target], [first, second])] {
            let web = fetcher(redirects)
            let page = await web.page(URL(string: first)!)
            #expect(!page.isOK && page.html.isEmpty)
            #expect(RedirectingShop.asked == asked)
            RedirectingShop.asked = []
            #expect(await web.image(URL(string: first)!) == nil)
            #expect(RedirectingShop.asked == asked)
        }
    }

    @Test func ordinaryRedirectsStillWork() async {
        let hops = ["http://shop.example/a", "https://shop.example/a", "https://www.shop.example/a", "https://uk.shop.example/en-gb/a?x=1"]
        let web = fetcher(Dictionary(uniqueKeysWithValues: zip(hops, hops.dropFirst())))
        let page = await web.page(URL(string: hops[0])!)
        #expect(page.isOK && page.html == "hello" && page.finalURL == hops[3])
        #expect(RedirectingShop.asked == hops)
        #expect(await web.image(URL(string: hops[1])!) == Data("hello".utf8))
    }

    @Test func aHopOverHTTPIsAskedForOverHTTPS() async {
        let page = await fetcher(["https://shop.example/a": "http://www.shop.example/b"]).page(URL(string: "https://shop.example/a")!)
        #expect(page.isOK && RedirectingShop.asked == ["https://shop.example/a", "https://www.shop.example/b"])
    }

    @Test func aPrivatePageIsNeverAskedFor() async {
        let page = await fetcher([:]).page(URL(string: "http://192.168.1.1/")!)
        #expect(page.status == nil && page.error != nil && RedirectingShop.asked.isEmpty)
    }
}

private final class RedirectingShop: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var redirects: [String: String] = [:]
    nonisolated(unsafe) static var asked: [String] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        Self.asked.append(url.absoluteString)
        if let target = Self.redirects[url.absoluteString] {
            let response = HTTPURLResponse(url: url, statusCode: 302, httpVersion: nil, headerFields: ["Location": target])!
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: URL(string: target)!), redirectResponse: response)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        } else {
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data("hello".utf8))
        }
        client?.urlProtocolDidFinishLoading(self)
    }
}
