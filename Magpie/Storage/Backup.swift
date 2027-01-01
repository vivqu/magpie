import CoreData
import Foundation
import SQLite3
import SwiftData

/// A copy of the whole collection in one folder: the database, every photo, the list of categories, and a CSV file that opens without Magpie.
enum Backup {
    enum Problem: LocalizedError {
        case notABackup, noPhotos, tooNew, incomplete, badCopy(String)

        var errorDescription: String? {
            switch self {
            case .notABackup: "That folder isn’t a Magpie backup."
            case .noPhotos: "That backup has no photos in it."
            case .tooNew: "That backup was made by a newer Magpie."
            case .incomplete: "Some photos couldn’t be copied, so the backup wasn’t kept."
            case .badCopy(let reason): "The collection couldn’t be copied. \(reason)"
            }
        }
    }

    private static let store = "Magpie.store"
    private static let images = "Images"

    static func name(on date: Date = .now) -> String { "Magpie backup \(date.formatted(.iso8601.year().month().day()))" }

    /// Makes a backup at `destination`, which mustn't exist yet. It only gets its name once it's complete.
    static func make(at destination: URL, from folder: URL = Storage.folder, csv: String) throws {
        let files = FileManager.default
        guard !files.fileExists(atPath: destination.path) else { throw CocoaError(.fileWriteFileExists) }
        let partial = destination.deletingLastPathComponent().appending(path: ".\(destination.lastPathComponent) \(UUID().uuidString)", directoryHint: .isDirectory)
        try files.createDirectory(at: partial, withIntermediateDirectories: false)
        do {
            try copyStore(folder.appending(path: store), to: partial.appending(path: store))
            let photos = folder.appending(path: images)
            if files.fileExists(atPath: photos.path) {
                try files.copyItem(at: photos, to: partial.appending(path: images))
            } else {
                try files.createDirectory(at: partial.appending(path: images), withIntermediateDirectories: false)
            }
            try Data(csv.utf8).write(to: partial.appending(path: "Magpie.csv"))
            try copyCategories(from: folder, to: partial)
            guard try missing(from: partial).isSubset(of: missing(from: partial, photosIn: folder)) else { throw Problem.incomplete }
            try files.moveItem(at: partial, to: destination)
        } catch {
            try? files.removeItem(at: partial)
            throw error
        }
    }

    /// SQLite's own way to copy a database that's in use. It takes in changes that aren't in the main file yet.
    private static func copyStore(_ source: URL, to copy: URL) throws {
        var (from, to): (OpaquePointer?, OpaquePointer?)
        defer {
            sqlite3_close(from)
            sqlite3_close(to)
        }
        func fail(_ database: OpaquePointer?) -> Problem { .badCopy(sqlite3_errmsg(database).map { String(cString: $0) } ?? "") }
        guard sqlite3_open_v2(source.path, &from, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { throw fail(from) }
        guard sqlite3_open(copy.path, &to) == SQLITE_OK, let backup = sqlite3_backup_init(to, "main", from, "main") else { throw fail(to) }
        sqlite3_busy_timeout(from, 5000)
        let result = sqlite3_backup_step(backup, -1)
        sqlite3_backup_finish(backup)
        guard result == SQLITE_DONE else { throw fail(to) }
    }

    struct Contents: Equatable {
        var items: Int
        var photos: Int
        /// Photos the collection has, but whose files aren't in the backup.
        var missing: Int
    }

    /// Looks into a backup without changing it.
    static func check(_ backup: URL) throws -> Contents {
        let files = FileManager.default
        let store = backup.appending(path: store)
        guard files.fileExists(atPath: store.path),
              let metadata = try? NSPersistentStoreCoordinator.metadataForPersistentStore(type: .sqlite, at: store) else { throw Problem.notABackup }
        let known = MigrationPlan.schemas.map { "\($0.versionIdentifier.major).\($0.versionIdentifier.minor).\($0.versionIdentifier.patch)" }
        let versions = metadata[NSStoreModelVersionIdentifiersKey] as? [String] ?? []
        guard !versions.isEmpty else { throw Problem.notABackup }
        guard versions.contains(where: known.contains) else { throw Problem.tooNew }
        var isFolder: ObjCBool = false
        guard files.fileExists(atPath: backup.appending(path: images).path, isDirectory: &isFolder), isFolder.boolValue else { throw Problem.noPhotos }
        return try withCopy(of: backup) { context in
            Contents(items: try context.fetchCount(FetchDescriptor<Item>()), photos: try context.fetchCount(FetchDescriptor<ItemImage>(predicate: #Predicate { !$0.isUnused })),
                     missing: try missing(in: context, photosIn: backup).count)
        }
    }

    private static func missing(from backup: URL, photosIn folder: URL? = nil) throws -> Set<String> {
        try withCopy(of: backup) { try missing(in: $0, photosIn: folder ?? backup) }
    }

    private static func missing(in context: ModelContext, photosIn folder: URL) throws -> Set<String> {
        let photos = try context.fetch(FetchDescriptor<ItemImage>(predicate: #Predicate { !$0.isUnused }))
        let folder = folder.appending(path: images)
        return Set(photos.flatMap(\.allFiles).filter { !FileManager.default.fileExists(atPath: folder.appending(path: $0).path) })
    }

    /// Opening a database can change its files, so a copy is opened.
    private static func withCopy<Result>(of backup: URL, _ read: (ModelContext) throws -> Result) throws -> Result {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appending(path: "Magpie-\(UUID().uuidString)", directoryHint: .isDirectory)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: folder) }
        try copyStoreFiles(from: backup, to: folder)
        let schema = Schema(versionedSchema: SchemaV7.self)
        let container = try ModelContainer(for: schema, migrationPlan: MigrationPlan.self,
                                           configurations: ModelConfiguration(schema: schema, url: folder.appending(path: store)))
        return try withExtendedLifetime(container) { try read(ModelContext(container)) }
    }

    /// An automatic backup can have recent changes in the files beside the store.
    private static func copyStoreFiles(from backup: URL, to folder: URL) throws {
        for file in storeFiles where FileManager.default.fileExists(atPath: backup.appending(path: file).path) {
            try FileManager.default.copyItem(at: backup.appending(path: file), to: folder.appending(path: file))
        }
    }

    /// Backups made before there was such a file don't have one.
    private static func copyCategories(from source: URL, to destination: URL) throws {
        let (file, copy) = (source.appending(path: CategoryFile.name), destination.appending(path: CategoryFile.name))
        guard FileManager.default.fileExists(atPath: file.path), !FileManager.default.fileExists(atPath: copy.path) else { return }
        try FileManager.default.copyItem(at: file, to: copy)
    }

    private static let storeFiles = [store, "\(store)-wal", "\(store)-shm"]

    // MARK: Restoring

    /// The steps of a restore, kept as folder names so it carries on where it was if the Mac stops halfway.
    private static func ready(_ folder: URL) -> URL { folder.appending(path: "Restore ready", directoryHint: .isDirectory) }
    private static func moving(_ folder: URL) -> URL { folder.appending(path: "Restore moving in", directoryHint: .isDirectory) }

    /// Copies a backup next to the collection. It takes the collection's place the next time Magpie opens.
    static func prepareRestore(of backup: URL, in folder: URL = Storage.folder) throws {
        _ = try check(backup)
        let files = FileManager.default
        let partial = folder.appending(path: "Restore copying", directoryHint: .isDirectory)
        for old in [partial, ready(folder)] where files.fileExists(atPath: old.path) { try files.removeItem(at: old) }
        try files.createDirectory(at: partial, withIntermediateDirectories: true)
        do {
            try copyStoreFiles(from: backup, to: partial)
            try files.copyItem(at: backup.appending(path: images), to: partial.appending(path: images))
            try copyCategories(from: backup, to: partial)
            let stamp = Date.now.formatted(.iso8601.year().month().day().dateSeparator(.dash).time(includingFractionalSeconds: false).timeSeparator(.omitted))
            try Data("\(stamp) before restoring".utf8).write(to: partial.appending(path: "Name"))
            try files.moveItem(at: partial, to: ready(folder))
        } catch {
            try? files.removeItem(at: partial)
            throw error
        }
    }

    /// Runs before the collection is opened. The current one moves to Backups first, so a restore can be undone.
    static func finishRestore(in folder: URL) throws {
        let files = FileManager.default
        let entries = storeFiles + [images, "Loading photos.json"]
        if files.fileExists(atPath: ready(folder).path), !files.fileExists(atPath: moving(folder).path) {
            let name = try String(contentsOf: ready(folder).appending(path: "Name"), encoding: .utf8)
            let old = folder.appending(path: "Backups/\(name)", directoryHint: .isDirectory)
            try files.createDirectory(at: old, withIntermediateDirectories: true)
            for entry in entries where files.fileExists(atPath: folder.appending(path: entry).path) {
                try files.moveItem(at: folder.appending(path: entry), to: old.appending(path: entry))
            }
            // The list of categories only makes way for another. Without one in the backup, it stays, and Backups gets a copy.
            try copyCategories(from: folder, to: old)
            let categories = folder.appending(path: CategoryFile.name)
            if files.fileExists(atPath: ready(folder).appending(path: CategoryFile.name).path), files.fileExists(atPath: categories.path) {
                try files.removeItem(at: categories)
            }
            try files.moveItem(at: ready(folder), to: moving(folder))
        }
        guard files.fileExists(atPath: moving(folder).path) else { return }
        for entry in entries + [CategoryFile.name] where files.fileExists(atPath: moving(folder).appending(path: entry).path) {
            try files.moveItem(at: moving(folder).appending(path: entry), to: folder.appending(path: entry))
        }
        try files.removeItem(at: moving(folder))
    }
}
