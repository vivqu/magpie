import Foundation
import MagpieCore
import SwiftData
import Synchronization
import Testing
@testable import Magpie

/// categories.json, with made-up lists in temporary folders. Claude is never asked.
@MainActor @Suite struct CategoryFileTests {
    let folder: TemporaryFolder
    var collection: URL { folder.url.appending(path: "Collection", directoryHint: .isDirectory) }
    var file: CategoryFile { CategoryFile(folder: collection) }
    var url: URL { collection.appending(path: CategoryFile.name) }
    static let own = #"[{"category": "Garden", "types": ["Pots"]}]"#

    init() throws { folder = try TemporaryFolder() }

    private func open(_ url: URL) throws -> ModelContext {
        let container = try Storage.open(in: url)
        folder.containers.append(container)
        return container.mainContext
    }

    private func text(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }

    /// Reads a made-up page, and gives back the form and what Maggie would have been sent.
    private func add(in context: ModelContext, answer: Maggie.Answer = Maggie.Answer()) async throws -> (draft: ItemDraft, sent: Maggie.Page) {
        let sent = Mutex<Maggie.Page?>(nil)
        let words = "<title>Clay pot</title><main>" + (0..<30).map { "<p>Detail \($0) of the pot</p>" }.joined() + "</main>"
        let html = #"<script type="application/ld+json">{"@type":"Product","name":"Clay pot","brand":"Jo"}</script>"# + words
        let reader = ShopReader(page: { WebFetcher.Page(status: 200, finalURL: $0.absoluteString, html: html) }, image: { _ in nil }, rate: { _ in nil },
                                ask: { page in
                                    sent.withLock { $0 = page }
                                    return .success(answer)
                                })
        let draft = ItemDraft(newIn: context, link: "https://shop.example/products/pot-\(UUID())", files: ImageFiles(folder: collection.appending(path: "Images")))
        draft.categoryFile = file
        draft.startReading(with: reader)
        await draft.finishReading()
        return (draft, try #require(sent.withLock { $0 }))
    }

    @Test func aNewCollectionGetsTheStandardSet() throws {
        _ = try open(collection)
        #expect(Categories(json: try Data(contentsOf: url)) == .standard)
        #expect(file.read().categories == .standard && !file.read().isBroken)
    }

    @Test func anEditIsUsedAtOnceAndKept() async throws {
        let context = try open(collection)
        #expect(try await add(in: context).sent.categories == .standard)
        try Data(Self.own.utf8).write(to: url)
        var answer = Maggie.Answer()
        (answer.category, answer.type) = ("Garden", "Pots")
        let (draft, sent) = try await add(in: context, answer: answer)
        #expect(sent.categories.groups == [Categories.Group(category: "Garden", types: ["Pots"])])
        #expect(draft.fields.category == "Garden" && draft.fields.type == "Pots" && draft.message.isEmpty)

        // Opened again, as after a restart.
        folder.containers = []
        _ = try open(collection)
        #expect(text(url) == Self.own)
    }

    @Test func aBrokenFileIsLeftAloneAndSaid() async throws {
        try FileManager.default.createDirectory(at: collection, withIntermediateDirectories: true)
        let broken = #"[{"category": "Garden", "types": ["Pots"]"#
        try Data(broken.utf8).write(to: url)
        let context = try open(collection)
        let (draft, sent) = try await add(in: context)
        #expect(sent.categories == .standard && draft.message == CategoryFile.problem && draft.canSave)
        #expect(text(url) == broken)
    }

    @Test func onlyTheNamesOfCategoriesGoAlong() async throws {
        let context = try open(collection)
        let item = Item(position: 0, name: "Secret name", brand: "Secret brand", category: "Boats", type: "Secret type", url: "https://secret.example/x",
                        details: "Secret details", notes: "Secret notes", recommendedBy: "Secret friend")
        context.insert(item)
        item.price = Price(PriceDetails(originalAmount: 98_765, originalCurrency: "USD", usd: 98_765))
        context.insert(Item(position: 1, name: "Secret two", category: "home "))
        try context.save()
        let sent = try await add(in: context).sent
        #expect(sent.categories.groups == Categories.standard.groups + [Categories.Group(category: "Boats")])
        let everything = "\(sent)"
        #expect(!everything.localizedCaseInsensitiveContains("secret") && !everything.contains("98765"))
    }

    @Test func aBackupBringsTheListBack() throws {
        let context = try open(collection)
        try Data(Self.own.utf8).write(to: url)
        let backup = folder.url.appending(path: "Backup", directoryHint: .isDirectory)
        try Backup.make(at: backup, from: collection, csv: try CollectionFile.text(in: context))
        #expect(text(backup.appending(path: CategoryFile.name)) == Self.own)

        // The one it replaces is kept with the rest of the old collection.
        let second = folder.url.appending(path: "Second", directoryHint: .isDirectory)
        _ = try open(second)
        folder.containers.removeLast()
        try Backup.prepareRestore(of: backup, in: second)
        try Backup.finishRestore(in: second)
        #expect(text(second.appending(path: CategoryFile.name)) == Self.own)
        func old() throws -> [String?] {
            try FileManager.default.contentsOfDirectory(at: second.appending(path: "Backups"), includingPropertiesForKeys: nil)
                .map { text($0.appending(path: CategoryFile.name)) }
        }
        #expect(try old() == [String(decoding: Categories.standard.json, as: UTF8.self)])

        // A backup from before there was a list leaves the current one as it is.
        try FileManager.default.removeItem(at: second.appending(path: "Backups"))
        try FileManager.default.removeItem(at: backup.appending(path: CategoryFile.name))
        let changed = #"[{"category": "Boats", "types": []}]"#
        try Data(changed.utf8).write(to: second.appending(path: CategoryFile.name))
        try Backup.prepareRestore(of: backup, in: second)
        _ = try open(second)
        #expect(text(second.appending(path: CategoryFile.name)) == changed)
        #expect(try old() == [changed])
    }
}
