import Foundation

/// Tokens counted in Claude's replies, and what they come to at the published price.
public struct ClaudeUsage: Codable, Equatable, Sendable {
    public var requests = 0
    public var inputTokens = 0
    public var outputTokens = 0

    /// US dollars per million tokens for Claude Opus 5.6, from its page on platform.claude.com on 26 December 2026.
    static let inputPrice: Decimal = 4
    static let outputPrice: Decimal = 20

    public init(requests: Int = 0, inputTokens: Int = 0, outputTokens: Int = 0) {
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

/// Keeps each month's token counts in a small file beside the collection.
public struct UsageLog: Sendable {
    let file: URL

    public init(file: URL) { self.file = file }

    private func months() -> [String: ClaudeUsage] {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: ClaudeUsage].self, from: $0) } ?? [:]
    }

    private static func month(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month())
    }

    public func usage(for date: Date = .now) -> ClaudeUsage { months()[Self.month(date)] ?? ClaudeUsage() }

    public func add(_ usage: ClaudeUsage, on date: Date = .now) throws {
        guard usage.requests > 0 else { return }
        var months = months()
        months[Self.month(date), default: ClaudeUsage()].add(usage)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(months).write(to: file, options: .atomic)
    }
}
