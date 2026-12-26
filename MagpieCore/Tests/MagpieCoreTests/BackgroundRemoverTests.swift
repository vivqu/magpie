import Foundation
import Testing
@testable import MagpieCore

@Suite(.serialized) struct BackgroundRemoverTests {
    private let size = BackgroundRemover.Size(width: 1536, height: 1024)

    private func remover() -> BackgroundRemover {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeOpenAI.self]
        return BackgroundRemover(configuration: configuration)
    }

    private func problem(_ status: Int, code: String? = nil, type: String? = nil, message: String = "") async -> BackgroundRemover.Problem? {
        FakeOpenAI.reply = (status, try! JSONSerialization.data(withJSONObject: ["error": ["code": code, "type": type, "message": message]]))
        guard case .failure(let problem) = await remover().remove(from: Data([1]), size: size, key: "made-up").0 else { return nil }
        return problem
    }

    @Test func onlyThePictureIsSent() async throws {
        FakeOpenAI.reply = (200, Data(#"{"data":[{"b64_json":"AQID"}],"usage":{"input_tokens":1700,"input_tokens_details":{"image_tokens":1500,"text_tokens":200},"output_tokens":1449}}"#.utf8))
        FakeOpenAI.count = 0
        let (result, usage) = await remover().remove(from: Data([9, 8, 7]), size: size, key: "made-up")
        #expect(try result.get() == Data([1, 2, 3]))
        #expect(usage.requests == 1 && usage.dollars == Decimal(string: "0.05647"))
        let request = try #require(FakeOpenAI.request)
        #expect(FakeOpenAI.count == 1 && request.url?.absoluteString == "https://api.openai.com/v1/images/edits" && request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer made-up")
        let body = try #require(JSONSerialization.jsonObject(with: BackgroundRemover.body(for: [Data([9, 8, 7])], prompt: BackgroundRemover.prompt, size: size)) as? [String: Any])
        #expect(Set(body.keys) == ["model", "prompt", "images", "background", "output_format", "quality", "size", "n", "store"])
        #expect(body["model"] as? String == "gpt-image-2.6-sunburst" && body["size"] as? String == "1536x1024" && body["quality"] as? String == "medium")
        #expect(body["background"] as? String == "transparent" && body["output_format"] as? String == "png" && body["store"] as? Bool == false)
        let prompt = try #require(body["prompt"] as? String)
        for words in ["Remove only the background", "same size, position, proportions, angle and crop", "same empty margin", "Don't zoom in, re-center, crop, rotate, redraw"] {
            #expect(prompt.contains(words))
        }
        #expect(body["images"] as? [[String: String]] == [["image_url": "data:image/png;base64,CQgH"]])
    }

    @Test func aCoverIsMadeFromAllThePhotos() async throws {
        FakeOpenAI.reply = (200, Data(#"{"data":[{"b64_json":"AQID"}],"usage":{"input_tokens":10,"input_tokens_details":{"image_tokens":10},"output_tokens":5}}"#.utf8))
        FakeOpenAI.count = 0
        let (result, usage) = await remover().cover(from: [Data([1]), Data([2])], of: .init(name: "Tank"), key: "made-up")
        #expect(try result.get() == Data([1, 2, 3]))
        #expect(usage.requests == 1 && FakeOpenAI.count == 1 && FakeOpenAI.request?.url?.absoluteString == "https://api.openai.com/v1/images/edits")
        let sent = BackgroundRemover.body(for: [Data([1]), Data([2])], prompt: BackgroundRemover.coverPrompt, size: BackgroundRemover.coverSize)
        let body = try #require(JSONSerialization.jsonObject(with: sent) as? [String: Any])
        #expect(Set(body.keys) == ["model", "prompt", "images", "background", "output_format", "quality", "size", "n", "store"])
        #expect(body["images"] as? [[String: String]] == [["image_url": "data:image/png;base64,AQ=="], ["image_url": "data:image/png;base64,Ag=="]])
        #expect(body["background"] as? String == "transparent" && body["size"] as? String == "1536x1536" && body["n"] as? Int == 1)
        let prompt = try #require(body["prompt"] as? String)
        for words in ["flat lay", "people", "props", "fully transparent", "same margin on every side", "don't invent"] { #expect(prompt.contains(words)) }
    }

    @Test func aCoverSaysWhichProductItIs() {
        let all = BackgroundRemover.coverPrompt(for: .init(name: "Nida  Tank", type: "Tops", details: "Black cotton.\nCropped."))
        #expect(all.hasPrefix(BackgroundRemover.coverPrompt) && all.hasSuffix("\nName: Nida Tank\nType: Tops\nDescription: Black cotton. Cropped."))
        let some = BackgroundRemover.coverPrompt(for: .init(name: " ", type: "Tops"))
        #expect(some.hasSuffix("\nType: Tops") && !some.contains("Name:") && !some.contains("Description:"))
        #expect(BackgroundRemover.coverPrompt(for: .init(name: " \n")) == BackgroundRemover.coverPrompt)
        #expect(BackgroundRemover.coverPrompt(for: .init(details: String(repeating: "a", count: 5000))).count < BackgroundRemover.coverPrompt.count + 1400)
    }

    @Test func problemsAreToldApart() async {
        FakeOpenAI.count = 0
        #expect(await problem(401, code: "invalid_api_key", message: "Verify your key") == .keyNotAccepted)
        #expect(await problem(429, code: "credit_balance_exhausted") == .noCredit)
        #expect(await problem(429, type: "insufficient_quota") == .noCredit)
        #expect(await problem(429, code: "project_spend_limit_exceeded") == .spendingLimit)
        #expect(await problem(403, message: "Your organization must be verified to use the model") == .notVerified)
        #expect(await problem(400, code: "moderation_blocked") == .refused)
        #expect(await problem(429, code: "rate_limit_exceeded") == .busy)
        #expect(await problem(503, type: "service_unavailable_error") == .busy)
        #expect(await problem(400) == .failed)
        #expect(await problem(200) == .failed)
        #expect(FakeOpenAI.count == 10)
    }

    @Test func offlineAndTimeoutsArentTriedAgain() async {
        for (code, expected) in [(URLError.notConnectedToInternet, BackgroundRemover.Problem.offline), (.timedOut, .noAnswer), (.networkConnectionLost, .noAnswer)] {
            (FakeOpenAI.reply, FakeOpenAI.failure, FakeOpenAI.count) = (nil, code, 0)
            let (result, usage) = await remover().remove(from: Data(), size: size, key: "made-up")
            #expect(result == .failure(expected) && usage == ImageUsage() && FakeOpenAI.count == 1)
        }
    }

    @Test(arguments: [(200, "Valid API key added."), (401, "OpenAI didn’t accept this key"), (500, "Couldn’t reach OpenAI"),
                      (403, "Key saved. It isn’t allowed to list models, so it couldn’t be checked.")])
    func keyCheck(status: Int, expected: String) async {
        FakeOpenAI.reply = (status, Data("{}".utf8))
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeOpenAI.self]
        #expect(await OpenAIKeyCheck.message(for: "made-up", configuration: configuration) == expected)
        #expect(FakeOpenAI.request?.url?.absoluteString == "https://api.openai.com/v1/models" && FakeOpenAI.request?.httpMethod == "GET")
    }

    @Test func sizesKeepThePhotosShapeWithinTheLimits() {
        typealias Size = BackgroundRemover.Size
        #expect(BackgroundRemover.size(width: 3000, height: 2000) == Size(width: 1536, height: 1024))
        #expect(BackgroundRemover.size(width: 1024, height: 1024) == Size(width: 1024, height: 1024))
        #expect(BackgroundRemover.size(width: 300, height: 300) == Size(width: 816, height: 816))
        for width in stride(from: 40, through: 6000, by: 173) {
            for height in stride(from: 40, through: 6000, by: 131) {
                let size = BackgroundRemover.size(width: width, height: height)
                let (w, h) = (size.width, size.height)
                let isFine = w % 16 == 0 && h % 16 == 0 && w * h >= 655_360 && max(w, h) <= 1552 && w <= 3 * h && h <= 3 * w
                #expect(isFine, "\(width)x\(height) became \(w)x\(h)")
                let shape = min(max(Double(width) / Double(height), 1.0 / 3), 3)
                #expect(abs(Double(w) / Double(h) / shape - 1) < 0.035, "\(width)x\(height) became \(w)x\(h)")
            }
        }
    }
}

private final class FakeOpenAI: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var reply: (Int, Data)?
    nonisolated(unsafe) static var failure = URLError.notConnectedToInternet
    nonisolated(unsafe) static var request: URLRequest?
    nonisolated(unsafe) static var count = 0

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        Self.request = request
        Self.count += 1
        guard let (status, data) = Self.reply else {
            client?.urlProtocol(self, didFailWithError: URLError(Self.failure))
            return
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!,
                            cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
}
