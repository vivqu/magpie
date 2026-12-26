import Foundation
import SwiftData

/// Where everything is kept: ~/Library/Application Support/Magpie.
enum Storage {
    static var folder: URL { .applicationSupportDirectory.appending(path: "Magpie", directoryHint: .isDirectory) }

    static func open(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema(versionedSchema: SchemaV1.self)
        guard !inMemory else {
            return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return try ModelContainer(
            for: schema, configurations: ModelConfiguration(schema: schema, url: folder.appending(path: "Magpie.store")))
    }
}
