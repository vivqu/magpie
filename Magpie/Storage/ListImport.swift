import AppKit
import MagpieCore
import SwiftData

/// Why a file can't be added as it is.
struct ImportIssue: Equatable {
    enum Kind: Equatable {
        case notCSV
        case missingColumns([String])
        /// Fewer than 40% of its rows can't be read, so the others can be added.
        case someRows(CollectionFile.Import)
        case manyRows(failed: Int, of: Int)
    }

    let file: String
    let kind: Kind

    var title: String {
        switch kind {
        case .notCSV: "“\(file)” isn’t a CSV file."
        case .missingColumns(let names): "“\(file)” is missing \(count(names.count, "column"))."
        case .someRows(let found): "\(found.new.count) of \(found.count) items \(found.new.count == 1 ? "is" : "are") ready to add."
        case .manyRows: "“\(file)” has multiple issues."
        }
    }

    var text: String {
        switch kind {
        case .notCSV: "In Numbers, Excel or Google Sheets, export the list as CSV. Or give this to Claude along with the file."
        case .missingColumns(let names): "\(names.formatted(Self.list)). Give this to Claude to fix the file, or add \(names.count == 1 ? "it" : "them") yourself."
        case .someRows(let found):
            (found.failures.count == 1 ? "This row in “\(file)” can’t be read." : "These \(found.failures.count) rows in “\(file)” can’t be read.")
                + (found.here > 0 ? " \(count(found.here, "item")) you already have won’t change." : "")
        case .manyRows(let failed, let all): "\(failed) of its \(count(all, "row")) can’t be read. Give this to Claude to fix the file."
        }
    }

    /// Nil when it isn't something for Claude.
    var prompt: String? {
        switch kind {
        case .notCSV: Self.makeAFile
        case .missingColumns(let names):
            "My CSV file for Magpie is missing \(names.count == 1 ? "this column" : "these columns"): \(names.joined(separator: ", ")). \(Self.fixIt)"
        case .someRows: nil
        case .manyRows: "Many rows in my CSV file for Magpie can't be read. \(Self.fixIt)"
        }
    }

    /// The same words as in GETTING_STARTED.md.
    static let makeAFile = "Read GETTING_STARTED.md in my magpie folder. Then turn the list I'm giving you into a CSV file I can import into Magpie."
    private static let fixIt = "Read GETTING_STARTED.md in my magpie folder, then fix the file. Leave blank anything you don't know."
    /// "a, b and c", whatever the Mac's language is.
    private static let list = ListFormatStyle<StringStyle, [String]>.list(type: .and).locale(Locale(identifier: "en_GB"))
}

/// Bringing in a list, from the empty Explore screen or from Settings.
@MainActor @Observable
final class ListImport {
    /// What happened, in a sentence.
    var status = ""
    var issue: ImportIssue?
    /// Items to add, once it's confirmed.
    var found: CollectionFile.Import?

    func choose(_ context: ModelContext) {
        let panel = NSOpenPanel()
        // Any file can be chosen, so that one that isn't a CSV file gets an explanation.
        panel.allowedContentTypes = []
        guard panel.runModal() == .OK, let url = panel.url else { return }
        read(url, in: context)
    }

    /// Looks at the file. Nothing is added yet.
    func read(_ url: URL, in context: ModelContext) {
        (status, issue, found) = ("", nil, nil)
        let name = url.lastPathComponent
        do {
            let values = try url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
            // Some documents are folders, and no list is this large.
            guard values.isDirectory != true, (values.fileSize ?? 0) < 50_000_000 else { return issue = ImportIssue(file: name, kind: .notCSV) }
            switch Catalog.read(try Data(contentsOf: url)) {
            case .notCSV: issue = ImportIssue(file: name, kind: .notCSV)
            case .missingColumns(let names): issue = ImportIssue(file: name, kind: .missingColumns(names))
            case .rows(let result):
                if result.hasManyFailures {
                    issue = ImportIssue(file: name, kind: .manyRows(failed: result.failures.count, of: result.items.count + result.failures.count))
                    return
                }
                let checked = try CollectionFile.check(result, in: context)
                if !checked.failures.isEmpty {
                    issue = ImportIssue(file: name, kind: .someRows(checked))
                } else if checked.new.isEmpty {
                    status = checked.here == 0 ? "There are no items in that file." : "You already have every item in that file."
                } else {
                    found = checked
                }
            }
        } catch {
            status = "Couldn’t read the file. \(error.localizedDescription)"
        }
    }

    func add(_ found: CollectionFile.Import, to context: ModelContext) {
        issue = nil
        do {
            try CollectionFile.add(found.new, to: context)
            status = "Added \(count(found.new.count, "item")). To get their photos, use Download missing photos."
            MissingPhotos.shared.check(context)
        } catch {
            status = "Nothing was added. \(error.localizedDescription)"
        }
    }
}

/// The guide inside the app, for giving to Claude.
enum Guide {
    static let name = "GETTING_STARTED.md"
    static let file = Bundle.main.url(forResource: "GETTING_STARTED", withExtension: "md")

    @MainActor static func showInFinder() {
        if let file { NSWorkspace.shared.activateFileViewerSelecting([file]) }
    }
}
