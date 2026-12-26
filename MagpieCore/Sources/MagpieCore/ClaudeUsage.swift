import Foundation

/// What one service counted, which can be added up over a month.
public protocol UsageCount: Codable, Equatable, Sendable {
    init()
    var requests: Int { get }
    mutating func add(_ other: Self)
}

/// Tokens counted in Claude's replies, and what they come to at the published price.
public struct ClaudeUsage: UsageCount {
    public var requests = 0
    public var inputTokens = 0
    public var outputTokens = 0

    /// US dollars per million tokens for Claude Opus 5.6, from its page on platform.claude.com on 26 December 2026.
    static let inputPrice: Decimal = 4
    static let outputPrice: Decimal = 20

    public init() {}

    public init(requests: Int = 0, inputTokens: Int, outputTokens: Int) {
        self.requests = requests
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
    }

    /// Reads the usage block of a reply. Output already includes thinking.
    init(_ usage: [String: Any]) {
        self.init(requests: 1, inputTokens: max(0, usage["input_tokens"] as? Int ?? 0),
                  outputTokens: max(0, usage["output_tokens"] as? Int ?? 0))
    }

    public mutating func add(_ other: ClaudeUsage) {
        requests += other.requests
        inputTokens += other.inputTokens
        outputTokens += other.outputTokens
    }

    public var dollars: Decimal {
        (Decimal(inputTokens) * Self.inputPrice + Decimal(outputTokens) * Self.outputPrice) / 1_000_000
    }
}

/// Tokens counted in OpenAI's replies for edited photos, and what they come to at the published price.
public struct ImageUsage: UsageCount {
    public var requests = 0
    public var textInputTokens = 0
    public var imageInputTokens = 0
    public var outputTokens = 0

    /// US dollars per million tokens for GPT Image 2.6 Sunburst, from OpenAI's pricing page on 26 December 2026.
    static let textInputPrice: Decimal = 5
    static let imageInputPrice: Decimal = 8
    static let outputPrice: Decimal = 30

    public init() {}

    /// Reads the usage block of a reply.
    init(_ usage: [String: Any]) {
        func count(_ value: Any?) -> Int { max(0, value as? Int ?? 0) }
        let details = usage["input_tokens_details"] as? [String: Any] ?? [:]
        requests = 1
        textInputTokens = count(details["text_tokens"])
        // Anything that isn't text is counted as picture, the higher price.
        imageInputTokens = max(count(details["image_tokens"]), count(usage["input_tokens"]) - textInputTokens)
        outputTokens = count(usage["output_tokens"])
    }

    public mutating func add(_ other: ImageUsage) {
        requests += other.requests
        textInputTokens += other.textInputTokens
        imageInputTokens += other.imageInputTokens
        outputTokens += other.outputTokens
    }

    public var dollars: Decimal {
        (Decimal(textInputTokens) * Self.textInputPrice + Decimal(imageInputTokens) * Self.imageInputPrice
            + Decimal(outputTokens) * Self.outputPrice) / 1_000_000
    }
}

/// Keeps each month's token counts in a small file beside the collection.
public struct UsageLog<Usage: UsageCount>: Sendable {
    let file: URL

    public init(file: URL) { self.file = file }

    private func months() -> [String: Usage] {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: Usage].self, from: $0) } ?? [:]
    }

    private static func month(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month())
    }

    public func usage(for date: Date = .now) -> Usage { months()[Self.month(date)] ?? Usage() }

    public func add(_ usage: Usage, on date: Date = .now) throws {
        guard usage.requests > 0 else { return }
        var months = months()
        months[Self.month(date), default: Usage()].add(usage)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(months).write(to: file, options: .atomic)
    }
}
