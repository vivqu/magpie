import AppKit
import MagpieCore
import SwiftData
import SwiftUI
import Testing
@testable import Magpie

/// An empty collection's screens, and what an import finds.
@MainActor @Suite struct EmptyTests {
    private static let columns = ["id", "brand", "name", "category", "type", "price_usd", "original_price", "original_currency", "fx_rate_to_usd", "fx_date",
                                  "price_entered_by", "url", "image_url", "where_to_buy", "found_through", "found_through_url", "description", "notes", "date_added"]

    private static func row(_ values: [String: String]) -> [String] { columns.map { values[$0] ?? "" } }
    private static func good(_ number: Int) -> [String] { row(["id": "made-up-\(number)", "name": "Mug \(number)"]) }

    /// Eight of 44 rows can't be read, some of them for a price.
    private static var someBad: String {
        let bad: [Int: [String: String]] = [
            7: ["id": "a"], 12: ["id": "b", "name": "Lamp", "original_price": "20"], 19: ["id": "c", "name": "Coat", "original_price": "$1,299"], 20: ["id": "d"],
            26: ["id": "e", "name": "Vase", "original_price": "about 80"], 31: ["id": "f"], 32: ["id": "g", "name": "Rug", "original_price": "5"],
            40: ["id": "h", "name": "Ring", "price_usd": "5", "original_price": "5"],
        ]
        return CSV.write([columns] + (2...45).map { number in bad[number].map(row) ?? good(number) })
    }

    private static func file(good goodCount: Int, bad: Int) -> String {
        CSV.write([columns] + (0..<goodCount).map(good) + (0..<bad).map { row(["id": "bad-\($0)"]) })
    }

    private func read(_ text: String, name: String = "my-list.csv", in context: ModelContext) throws -> ListImport {
        let folder = try TemporaryFolder()
        let url = folder.url.appending(path: name)
        try Data(text.utf8).write(to: url)
        let list = ListImport()
        list.read(url, in: context)
        return list
    }

    private func isEmpty(_ context: ModelContext) throws -> Bool { try context.fetchCount(FetchDescriptor<Item>()) == 0 }

    // MARK: What an import finds

    @Test func anotherKindOfFile() throws {
        let context = try collectionForScreen().mainContext
        let list = try read("PK\u{3}\u{4}\u{0}", name: "wishlist.xlsx", in: context)
        let issue = try #require(list.issue)
        #expect(issue.kind == .notCSV && list.found == nil)
        #expect(issue.title == "“wishlist.xlsx” isn’t a CSV file.")
        #expect(issue.text == "In Numbers, Excel or Google Sheets, export the list as CSV. Or give this to Claude along with the file.")
        #expect(issue.prompt == "Read GETTING_STARTED.md in my magpie folder. Then turn the list I'm giving you into a CSV file I can import into Magpie.")
        // Some documents are folders.
        let folder = try TemporaryFolder()
        list.read(folder.url, in: context)
        #expect(list.issue?.kind == .notCSV)
        #expect(try isEmpty(context))
    }

    @Test func columnsMissing() throws {
        let context = try collectionForScreen().mainContext
        func issue(without names: [String]) throws -> ImportIssue {
            let kept = Self.columns.filter { !names.contains($0) }
            return try #require(try read(CSV.write([kept, kept.map { _ in "x" }]), in: context).issue)
        }
        let three = try issue(without: ["original_currency", "url", "date_added"])
        #expect(three.title == "“my-list.csv” is missing 3 columns.")
        #expect(three.text == "original_currency, url and date_added. Give this to Claude to fix the file, or add them yourself.")
        #expect(three.prompt == "My CSV file for Magpie is missing these columns: original_currency, url, date_added. Read GETTING_STARTED.md in my magpie folder, then fix the file. Leave blank anything you don't know.")
        let one = try issue(without: ["url"])
        #expect(one.title == "“my-list.csv” is missing 1 column.")
        #expect(one.text == "url. Give this to Claude to fix the file, or add it yourself.")
        #expect(one.prompt?.contains("missing this column: url. Read") == true)
        #expect(try isEmpty(context))
    }

    @Test func someRowsCantBeRead() throws {
        let context = try collectionForScreen().mainContext
        let list = try read(Self.someBad, in: context)
        let issue = try #require(list.issue)
        guard case .someRows(let found) = issue.kind else { Issue.record("\(issue.kind)"); return }
        #expect(issue.title == "36 of 44 items are ready to add." && issue.text == "These 8 rows in “my-list.csv” can’t be read." && issue.prompt == nil)
        #expect(found.failures.map(\.row) == [7, 12, 19, 20, 26, 31, 32, 40])
        #expect(found.failures.map(\.reason).prefix(3) == ["It has no name.", "The price has no currency, such as USD.", "The price “$1,299” has to be a plain number, such as 1299.00."])
        // Nothing yet. Then only the rows that can be read.
        #expect(try isEmpty(context))
        list.add(found, to: context)
        #expect(try context.fetchCount(FetchDescriptor<Item>()) == 36 && list.issue == nil)

        // The file again, with one row fixed: the 36 are skipped.
        let again = try read(Self.someBad.replacingOccurrences(of: "\na,,,", with: "\na,,Bowl,"), in: context)
        #expect(again.issue?.title == "1 of 44 items is ready to add.")
        #expect(again.issue?.text == "These 7 rows in “my-list.csv” can’t be read. 36 items you already have won’t change.")
    }

    /// From 40% unreadable rows, nothing is added.
    @Test func manyRowsCantBeRead() throws {
        let context = try collectionForScreen().mainContext
        let issue = try #require(try read(Self.file(good: 17, bad: 27), in: context).issue)
        #expect(issue.kind == .manyRows(failed: 27, of: 44))
        #expect(issue.title == "“my-list.csv” has multiple issues." && issue.text == "27 of its 44 rows can’t be read. Give this to Claude to fix the file.")
        #expect(issue.prompt == "Many rows in my CSV file for Magpie can't be read. Read GETTING_STARTED.md in my magpie folder, then fix the file. Leave blank anything you don't know.")
        #expect(try read(Self.file(good: 6, bad: 4), in: context).issue?.kind == .manyRows(failed: 4, of: 10))
        if case .someRows = try read(Self.file(good: 61, bad: 39), in: context).issue?.kind {} else { Issue.record("39% should be listed") }
        #expect(try isEmpty(context))
    }

    @Test func aCleanFileOnlyAsks() throws {
        let context = try collectionForScreen().mainContext
        let list = try read(Self.file(good: 3, bad: 0), in: context)
        #expect(list.issue == nil && list.found?.new.count == 3)
        #expect(try isEmpty(context))
        list.add(try #require(list.found), to: context)
        let again = try read(Self.file(good: 3, bad: 0), in: context)
        #expect(again.issue == nil && again.found == nil && again.status == "You already have every item in that file.")
        let more = try read(Self.file(good: 5, bad: 0), in: context)
        #expect(more.found?.new.count == 2 && more.found?.here == 3)
        #expect(try read(Self.file(good: 0, bad: 0), in: context).status == "There are no items in that file.")
    }

    // MARK: The guide

    /// The guide is in the app, the same as in the project. No list is.
    @Test func theAppHasTheGuideAndNoList() throws {
        let guide = try String(contentsOf: try #require(Guide.file), encoding: .utf8)
        let project = URL(filePath: #filePath).appending(path: "../../GETTING_STARTED.md").standardized
        #expect(try String(contentsOf: project, encoding: .utf8) == guide)
        #expect(guide.contains(ImportIssue.makeAFile))
        let files = FileManager.default.enumerator(atPath: try #require(Bundle.main.resourcePath))?.allObjects as? [String]
        #expect(try #require(files).contains("GETTING_STARTED.md") && files?.contains { $0.lowercased().hasSuffix(".csv") } == false)
    }

    // MARK: On screen

    /// Every state, at the usual size and the smallest. `TEST_RUNNER_PICTURES=<folder>` keeps the pictures.
    @Test(arguments: [Theme.Size.window, Theme.Size.minimumWindow]) func everyStateIsDrawn(size: CGSize) async throws {
        let container = try collectionForScreen()
        let context = container.mainContext
        let folder = try TemporaryFolder()
        // Under the title bar.
        let room = CGSize(width: size.width, height: size.height - 52)
        let without = { (names: [String]) in CSV.write([Self.columns.filter { !names.contains($0) }]) }
        let results: [(String, ListImport)] = [
            ("b-explore", ListImport()),
            ("e-not-csv", try read("PK\u{0}", name: "wishlist.xlsx", in: context)),
            ("f-columns", try read(without(["original_currency", "url", "date_added"]), in: context)),
            ("f-all-columns", try read("Title,Price,Link\nMug,5,x", in: context)),
            ("g-some-rows", try read(Self.someBad, in: context)),
            ("g-two-rows", try read(Self.file(good: 9, bad: 2), in: context)),
            ("h-many-rows", try read(Self.file(good: 17, bad: 27), in: context)),
        ]
        var drawn: [(String, AnyView, CGSize)] = [
            ("a-loading", AnyView(LoadingScreen(progress: 1, list: folder.url.appending(path: "none.json"))), size),
            ("c-saved", AnyView(SavedScreen()), room),
            ("c-collection", AnyView(CollectionScreen()), room),
            ("d-search", AnyView(SavedScreen(search: ListSearch(text: .constant("")))), room),
            ("d-search-typed", AnyView(SavedScreen(search: ListSearch(text: .constant("mug")))), room),
            ("explore-screen", AnyView(ExploreScreen(open: { _ in })), room),
        ]
        // The results come in after the screen is there, as they do in the app.
        let shown = results.map { _ in ListImport() }
        drawn += zip(results, shown).map { ($0.0, AnyView(EmptyExplore(list: $1)), room) }
        drawn += results.dropFirst().map { ("settings-" + $0, AnyView(IssueSheet(issue: $1.issue!, list: $1)), CGSize(width: 616, height: 420)) }
        let windows = drawn.map { name, view, size in
            let host = NSHostingView(rootView: view.modelContainer(container).background(Theme.Colors.paper))
            host.frame = NSRect(origin: .zero, size: size)
            let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            return (name, host, window)
        }
        try await Task.sleep(for: .seconds(1))
        for (result, list) in zip(results, shown) { list.issue = result.1.issue }
        try await Task.sleep(for: .seconds(1.5))
        for (name, host, _) in windows {
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let paper = bitmap.colorAt(x: 3, y: bitmap.pixelsHigh - 3)
            // The middle has the magpie or words on it.
            let middle = stride(from: 0, to: bitmap.pixelsHigh, by: 2).contains { y in
                stride(from: bitmap.pixelsWide * 2 / 5, to: bitmap.pixelsWide * 3 / 5, by: 2).contains { bitmap.colorAt(x: $0, y: y) != paper }
            }
            #expect(middle, "\(name)")
            if let folder = ProcessInfo.processInfo.environment["PICTURES"] {
                try bitmap.representation(using: .png, properties: [:])?.write(to: URL(filePath: folder).appending(path: "\(name)-\(Int(size.width)).png"))
            }
        }
    }

    /// The magpie and what's above the list part stay where they are, whatever the import found.
    @Test func nothingElseMoves() async throws {
        let container = try collectionForScreen()
        func top(_ list: ListImport) async throws -> [UInt8] {
            let host = NSHostingView(rootView: EmptyExplore(isShowing: false, list: list).modelContainer(container).background(Theme.Colors.paper))
            host.frame = NSRect(x: 0, y: 0, width: 1280, height: 748)
            let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            try await Task.sleep(for: .milliseconds(300))
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            return Array(UnsafeBufferPointer(start: bitmap.bitmapData!, count: bitmap.bytesPerRow * bitmap.pixelsHigh * 45 / 100))
        }
        let usual = try await top(ListImport())
        for text in ["", Self.someBad, Self.file(good: 17, bad: 27)] {
            let shown = try await top(try read(text, in: container.mainContext))
            #expect(shown == usual)
        }
    }

    /// One item is enough for the usual screens, with or without a photo.
    @Test func oneItemEndsIt() async throws {
        let container = try collectionForScreen()
        let list = try read(Self.file(good: 1, bad: 0), in: container.mainContext)
        let host = NSHostingView(rootView: ExploreScreen(open: { _ in }).modelContainer(container))
        host.frame = NSRect(x: 0, y: 0, width: 1280, height: 748)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        func inkRows() throws -> Int {
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let back = bitmap.colorAt(x: 3, y: 3)
            return (0..<bitmap.pixelsHigh).count { y in stride(from: bitmap.pixelsWide / 4, to: bitmap.pixelsWide * 3 / 4, by: 3).contains { bitmap.colorAt(x: $0, y: y) != back } }
        }
        try await Task.sleep(for: .milliseconds(700))
        let before = try inkRows()
        list.add(try #require(list.found), to: container.mainContext)
        try await Task.sleep(for: .milliseconds(700))
        #expect(try before > 150 && inkRows() < 60)
    }
}
