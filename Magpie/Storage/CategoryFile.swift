import Foundation
import MagpieCore
import SwiftData

/// The person's own list of categories and types: categories.json, next to the collection. It's edited by hand.
struct CategoryFile {
    static let name = "categories.json"
    static let problem = "Magpie couldn’t read your categories.json file, so Maggie used the standard categories."

    var folder: URL = Storage.folder

    private var url: URL { folder.appending(path: Self.name) }

    /// Gives a collection without the file the standard set. It never writes over a file, whatever is in it.
    func addIfMissing() { try? Categories.standard.json.write(to: url, options: .withoutOverwriting) }

    /// Read again each time, so an edit needs no restart.
    func read() -> (categories: Categories, isBroken: Bool) {
        guard FileManager.default.fileExists(atPath: url.path) else { return (.standard, false) }
        guard let data = try? Data(contentsOf: url), let categories = Categories(json: data) else { return (.standard, true) }
        return (categories, false)
    }
}
