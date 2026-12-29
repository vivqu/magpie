import CoreData
import Foundation
import SwiftData

/// Where everything is kept: ~/Library/Application Support/Magpie.
enum Storage {
    /// `-CollectionFolder <path>` opens another collection instead, for trying things out away from the real one.
    /// It starts empty, as any new collection does.
    static let otherFolder: URL? = (UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)["CollectionFolder"] as? String)
        .map { URL(filePath: $0, directoryHint: .isDirectory) }
    static let folder: URL = otherFolder ?? (Startup.isTesting ? testFolder() : realFolder)
    static let realFolder = URL.applicationSupportDirectory.appending(path: "Magpie", directoryHint: .isDirectory)

    /// An empty folder for each test run, so tests can't change the real collection.
    private static func testFolder() -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "Magpie tests \(UUID().uuidString)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func open(inMemory: Bool = false) throws -> ModelContainer {
        guard inMemory else { return try open(in: folder) }
        let schema = Schema(versionedSchema: SchemaV6.self)
        return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    }

    static func open(in folder: URL) throws -> ModelContainer {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Backup.finishRestore(in: folder)
        let store = folder.appending(path: "Magpie.store")
        try backUpBeforeMigration(store, in: folder)
        let schema = Schema(versionedSchema: SchemaV6.self)
        let container = try ModelContainer(
            for: schema, migrationPlan: MigrationPlan.self, configurations: ModelConfiguration(schema: schema, url: store))
        CategoryFile(folder: folder).addIfMissing()
        return container
    }

    /// Copies the collection to Backups when this version of the app is about to change its shape.
    private static func backUpBeforeMigration(_ store: URL, in folder: URL) throws {
        let files = FileManager.default
        guard files.fileExists(atPath: store.path) else { return }
        let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(type: .sqlite, at: store)
        let versions = (metadata[NSStoreModelVersionIdentifiersKey] as? [String]) ?? []
        let current = SchemaV6.versionIdentifier
        guard !versions.contains("\(current.major).\(current.minor).\(current.patch)") else { return }

        let stamp = Date.now.formatted(.iso8601.year().month().day().dateSeparator(.dash)
            .time(includingFractionalSeconds: false).timeSeparator(.omitted))
        let backup = folder.appending(path: "Backups/\(stamp) from version \(versions.first ?? "unknown")", directoryHint: .isDirectory)
        try files.createDirectory(at: backup, withIntermediateDirectories: true)
        // On a Mac's own disk the copies share space with the originals, so this is quick and takes almost none.
        let images = folder.appending(path: "Images")
        if files.fileExists(atPath: images.path) { try files.copyItem(at: images, to: backup.appending(path: "Images")) }
        let categories = folder.appending(path: CategoryFile.name)
        if files.fileExists(atPath: categories.path) { try files.copyItem(at: categories, to: backup.appending(path: CategoryFile.name)) }
        // Recent changes can still be in the files beside the store.
        for ending in ["", "-wal", "-shm"] {
            let file = URL(filePath: store.path + ending)
            if files.fileExists(atPath: file.path) {
                try files.copyItem(at: file, to: backup.appending(path: file.lastPathComponent))
            }
        }
    }
}
