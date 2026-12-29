import Foundation
import MagpieCore

extension KeychainStore {
    static let claudeKey = KeychainStore(service: "com.vivqu.Magpie", account: "Claude API key")
    static let openAIKey = KeychainStore(service: "com.vivqu.Magpie", account: "OpenAI API key")
}

extension UsageLog where Usage == ClaudeUsage {
    static var shared: Self { UsageLog(file: Storage.folder.appending(path: "Claude usage.json")) }
}

extension UsageLog where Usage == ImageUsage {
    static var images: Self { UsageLog(file: Storage.folder.appending(path: "OpenAI usage.json")) }
}

enum MaggieSettings {
    static let sendsPagesKey = "SendShopPagesToClaude"
    /// On until the user switches it off.
    static var sendsPages: Bool { UserDefaults.standard.object(forKey: sendsPagesKey) as? Bool ?? true }
}

extension ShopReader {
    /// The key is read from the Keychain for each question and never kept. Tests never get through to Claude.
    static let live = ShopReader { page in
        guard MaggieSettings.sendsPages, !Startup.isTesting else { return nil }
        guard let key = try? KeychainStore.claudeKey.read(), !key.isEmpty else { return .failure(.noKey) }
        let reply = await Maggie().read(page, key: key)
        await MainActor.run { try? UsageLog.shared.add(reply.usage) }
        return reply.result
    } choose: { photos, product in
        guard MaggieSettings.sendsPages, !Startup.isTesting else { return nil }
        guard let key = try? KeychainStore.claudeKey.read(), !key.isEmpty else { return .failure(.noKey) }
        let (result, usage) = await Maggie().choose(photos, of: product, key: key)
        await MainActor.run { try? UsageLog.shared.add(usage) }
        return result
    }
}
