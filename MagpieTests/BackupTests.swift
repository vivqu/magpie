import Foundation
import MagpieCore
import SwiftData
import Testing
@testable import Magpie

@MainActor @Suite struct BackupTests {
    let folder: TemporaryFolder
    var collection: URL { folder.url.appending(path: "Collection", directoryHint: .isDirectory) }
    var backup: URL { folder.url.appending(path: "Magpie backup", directoryHint: .isDirectory) }

    init() throws { folder = try TemporaryFolder() }

    private func open(_ url: URL) throws -> ModelContext {
        let container = try Storage.open(in: url)
        folder.containers.append(container)
        return container.mainContext
    }

    /// The sample with what only happens in the app: an added item, an uploaded photo, a price waiting for its rate, and links of each kind.
    private func fill(_ context: ModelContext) throws -> [Item] {
        try importSample(into: context)
        let items = try context.fetch(FetchDescriptor<Item>(sortBy: [SortDescriptor(\.position)]))
        let added = Item(position: -1, name: "Mine", brand: "Me, \"myself\"", category: "", notes: "=1+1\nand more", dateAdded: Date(timeIntervalSince1970: 1_798_300_000))
        context.insert(added)
        added.price = Price(PriceDetails(originalAmount: 12, originalCurrency: "EUR", usd: nil), isEnteredByHand: true)
        let files = ImageFiles(folder: collection.appending(path: "Images"))
        added.images.append(ItemImage(originalFile: try #require(try files.save(samplePNG())), order: 0, isUploaded: true))
        added.buyIn = .china
        (added.isOwned, added.size, added.fit) = (true, "38", "=Runs small,\nfine with thin socks")
        added.dateBought = Date(timeIntervalSince1970: 1_798_761_600)
        added.relate(to: items[0])
        #expect(items[1].suggest(items[2]) && items[3].suggest(items[4]))
        items[3].unrelate(from: items[4])
        try context.save()
        return [added] + items
    }

    private func everything(_ context: ModelContext) throws -> CatalogResult { Catalog.parse(try CollectionFile.text(in: context)) }

    @Test func aCSVFileBringsEverythingItCanBack() throws {
        let context = try open(collection)
        let items = try fill(context)
        let text = try CollectionFile.text(in: context)
        #expect(try CollectionFile.text(in: context) == text)

        // Nothing new for the collection it came from, and nothing changes.
        items[1].name = "Changed since"
        try context.save()
        let same = try CollectionFile.check(text, in: context)
        #expect(same.new.isEmpty && same.here == 105 && same.failures.isEmpty)
        try CollectionFile.add(Catalog.parse(text).items, to: context)
        #expect(try context.fetchCount(FetchDescriptor<Item>()) == 105 && items[1].name == "Changed since")

        // An empty collection gets all of it.
        let other = try open(folder.url.appending(path: "Other"))
        let new = try CollectionFile.check(text, in: other)
        #expect(new.new.count == 105 && new.here == 0)
        try CollectionFile.add(new.new, to: other)
        #expect(try CollectionFile.text(in: other) == text)
        let owned = try other.fetch(FetchDescriptor<Item>(predicate: #Predicate { $0.isOwned }))
        #expect(owned.count == 1 && owned[0].size == "38" && owned[0].fit == "=Runs small,\nfine with thin socks")
        #expect(owned[0].dateBought == Date(timeIntervalSince1970: 1_798_761_600))
        let links = try other.fetch(FetchDescriptor<ItemLink>())
        #expect(links.count == 3 && links.count(where: \.madeByMaggie) == 1 && links.count(where: \.isRemoved) == 1)
    }

    @Test func aBackupComesBackWhole() throws {
        let context = try open(collection)
        let mine = try #require(try fill(context).first)
        let photo = try #require(mine.images.first?.originalFile)
        let text = try CollectionFile.text(in: context)
        try Backup.make(at: backup, from: collection, csv: text)
        #expect(FileManager.default.fileExists(atPath: backup.appending(path: "Images/Small/\(photo)").path))
        #expect(try String(contentsOf: backup.appending(path: "Magpie.csv"), encoding: .utf8) == text)
        let contents = try Backup.check(backup)
        #expect(contents.items == 105 && contents.photos - contents.missing == 1)
        #expect(throws: CocoaError.self) { try Backup.make(at: backup, from: collection, csv: "") }

        // Things change, then the backup is restored in a second place, as after a restart.
        let second = folder.url.appending(path: "Second", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: second, withIntermediateDirectories: true)
        do {
            let later = try open(second)
            later.insert(Item(position: 0, name: "Only here", category: "Home"))
            try later.save()
        }
        folder.containers.removeLast()
        try Backup.prepareRestore(of: backup, in: second)
        let restored = try open(second)
        #expect(try CollectionFile.text(in: restored) == text)
        #expect(FileManager.default.contentsEqual(atPath: second.appending(path: "Images").path, andPath: collection.appending(path: "Images").path))

        // What was there before is in Backups, and nothing is left over.
        let old = try #require(try FileManager.default.contentsOfDirectory(at: second.appending(path: "Backups"), includingPropertiesForKeys: nil).first)
        #expect(old.lastPathComponent.hasSuffix("before restoring") && FileManager.default.fileExists(atPath: old.appending(path: "Magpie.store").path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: second.path).allSatisfy { !$0.hasPrefix("Restore") })
    }

    @Test func aRestoreThatStoppedHalfwayCarriesOn() throws {
        let files = FileManager.default
        func write(_ text: String, _ path: String) throws {
            let url = collection.appending(path: path)
            try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        func read(_ path: String) -> String? { try? String(contentsOf: collection.appending(path: path), encoding: .utf8) }
        // The old store was moved away already, but not its photos.
        try write("old", "Backups/x before restoring/Magpie.store")
        try write("old photo", "Images/a.png")
        try write("x before restoring", "Restore ready/Name")
        try write("new", "Restore ready/Magpie.store")
        try write("new photo", "Restore ready/Images/a.png")
        try Backup.finishRestore(in: collection)
        #expect(read("Magpie.store") == "new" && read("Images/a.png") == "new photo")
        #expect(read("Backups/x before restoring/Magpie.store") == "old" && read("Backups/x before restoring/Images/a.png") == "old photo")

        // The new store is in, but not its photos.
        try files.removeItem(at: collection.appending(path: "Images"))
        try write("newer photo", "Restore moving in/Images/a.png")
        try Backup.finishRestore(in: collection)
        #expect(read("Magpie.store") == "new" && read("Images/a.png") == "newer photo")
        #expect(!files.fileExists(atPath: collection.appending(path: "Restore moving in").path))
        try Backup.finishRestore(in: collection)
        #expect(read("Magpie.store") == "new")
    }

    @Test func otherFoldersAreRefused() throws {
        #expect(throws: Backup.Problem.self) { try Backup.check(folder.url) }
        try Data("not a database".utf8).write(to: folder.url.appending(path: "Magpie.store"))
        #expect(throws: Backup.Problem.self) { try Backup.prepareRestore(of: folder.url, in: collection) }
        #expect(!FileManager.default.fileExists(atPath: collection.appending(path: "Restore ready").path))
    }
}
