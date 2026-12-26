#if DEBUG
import AppKit
import MagpieCore
import SwiftData

/// Sorts the photos of items that were saved before Magpie chose between them.
/// `Magpie -ChoosePhotos <results file>` asks Maggie and changes nothing. `-ChooseOnly <ids>` limits it to some items.
/// Once the results have been looked over, `Magpie -KeepPhotos <results file>` applies them.
@MainActor
enum PhotoPass {
    struct Row: Codable {
        var id, name, outcome: String
        var files, shows: [String]
        var keep, badges: [Int]
        var dollars: Decimal
        /// The photos kept by an earlier run, when this one corrects it.
        var was: [Int]?
    }

    /// Vivian wants to be asked before this costs more.
    static let budget: Decimal = 1.5
    private static let arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
    static var results: String? { arguments["ChoosePhotos"] as? String }
    static var chosen: String? { arguments["KeepPhotos"] as? String }

    static func run(_ file: String, in context: ModelContext) async {
        let only = (arguments["ChooseOnly"] as? String).map { Set($0.split(separator: ",").map(String.init)) }
        let items = (try? context.fetch(FetchDescriptor<Item>(sortBy: [SortDescriptor(\.position)]))) ?? []
        var (rows, spent): ([Row], Decimal) = ([], 0)
        for item in items where isUnsorted(item) && only?.contains(item.catalogID ?? "") != false {
            guard spent < budget - 0.1 else { break }
            let names = item.orderedImages.map(\.originalFile)
            let before = UsageLog.shared.usage().dollars
            let result = await PhotoChooser().pick(from: names, of: product(item))
            let dollars = UsageLog.shared.usage().dollars - before
            spent += dollars
            rows.append(Row(id: item.catalogID ?? "", name: item.name, outcome: result.isMaggies ? "chosen" : "not asked: \(result.problem.map { "\($0)" } ?? "off")",
                            files: names, shows: result.choice.shows, keep: result.choice.keep, badges: result.choice.badges.sorted(), dollars: dollars))
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try? encoder.encode(rows).write(to: URL(filePath: file))
        }
        NSApp.terminate(nil)
    }

    static func product(_ item: Item) -> Maggie.Product {
        Maggie.Product(name: item.name, brand: item.brand, link: item.url.flatMap { URL(string: $0) })
    }

    /// Photos Vivian added, moved or removed are never touched.
    private static func isUnsorted(_ item: Item) -> Bool {
        item.orderedImages.count > 1 && !item.imageChosen && !item.images.contains(where: \.isUploaded)
    }

    /// Marks the photos that aren't needed, and moves their files to `aside`. Returns how many were kept and left out.
    static func apply(_ rows: [Row], in context: ModelContext, files: ImageFiles = .shared, aside: URL) throws -> (items: Int, kept: Int, unused: Int) {
        var total = (items: 0, kept: 0, unused: 0)
        let items = Dictionary(try context.fetch(FetchDescriptor<Item>()).map { ($0.catalogID ?? "", $0) }, uniquingKeysWith: { first, _ in first })
        var unused: [String] = []
        for row in rows where row.outcome == "chosen" && !row.keep.isEmpty {
            // Skipped if the photos have changed since they were looked at.
            guard let item = items[row.id], item.orderedImages.map(\.originalFile) == (row.was ?? Array(row.files.indices)).map({ row.files[$0] }),
                  row.was == nil ? isUnsorted(item) : !item.imageChosen && Set(item.images.map(\.originalFile)) == Set(row.files) else { continue }
            let images = row.files.compactMap { file in item.images.first { $0.originalFile == file } }
            // A photo that's wanted again gets its file back first.
            for name in row.keep.map({ row.files[$0] }) where !files.exists(name) {
                try FileManager.default.copyItem(at: aside.appending(path: name), to: files.original(name))
            }
            for (index, image) in images.enumerated() {
                image.isUnused = !row.keep.contains(index)
                image.order = row.keep.firstIndex(of: index) ?? row.keep.count + index
                image.hasBadge = row.badges.contains(index)
                if image.isUnused { unused.append(image.originalFile) }
            }
            total = (total.items + 1, total.kept + row.keep.count, total.unused + images.count - row.keep.count)
        }
        try context.save()
        try FileManager.default.createDirectory(at: aside, withIntermediateDirectories: true)
        for name in unused where files.exists(name) { try FileManager.default.moveItem(at: files.original(name), to: aside.appending(path: name)) }
        return total
    }
}
#endif
