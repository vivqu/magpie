import MagpieCore
import SwiftData
import SwiftUI

/// The order things are in on Collection, in each box too.
enum CollectionSort: String, CaseIterable, Identifiable {
    case newest, oldest, lowToHigh, highToLow

    var id: Self { self }
    var label: String {
        switch self {
        case .newest: "Newest first"
        case .oldest: "Oldest first"
        case .lowToHigh: "Price, low to high"
        case .highToLow: "Price, high to low"
        }
    }

    /// By when things were bought, or what was paid in US dollars. What isn't known goes last in both directions, and ties are
    /// as in `newestFirst`.
    @MainActor func sorted(_ items: [Item]) -> [Item] {
        let items = CollectionScreen.newestFirst(items)
        switch self {
        case .newest, .oldest:
            let dated = items.enumerated().filter { $0.element.dateBought != nil }.sorted { a, b in
                let (first, second) = (a.element.dateBought!, b.element.dateBought!)
                return first == second ? a.offset < b.offset : self == .newest ? first > second : first < second
            }
            return dated.map(\.element) + items.filter { $0.dateBought == nil }
        case .lowToHigh: return PriceOrder.lowToHigh.sorted(items) { $0.price?.usd }
        case .highToLow: return PriceOrder.highToLow.sorted(items) { $0.price?.usd }
        }
    }
}

/// How Collection is laid out.
enum CollectionLook: String, CaseIterable, Identifiable {
    case browse, byType, byColor

    var id: Self { self }
    var label: String {
        switch self {
        case .browse: "Browse"
        case .byType: "By type"
        case .byColor: "By color"
        }
    }
}

/// Everything the user owns, as pictures alone.
struct CollectionScreen: View {
    @Query(filter: #Predicate<Item> { $0.isOwned }, sort: \Item.position) private var items: [Item]
    /// Nil shows every one.
    @State private var category: String?
    @AppStorage("CollectionSort") private var sort = CollectionSort.newest
    @AppStorage("CollectionLook") private var look = CollectionLook.browse

    private let isShowing: Bool
    /// Goes up each time every category should show, and the view go back to Browse. Sorting isn't a filter.
    private let clears: Int
    private let search: ListSearch?
    private let add: () -> Void
    private let open: (Item) -> Void

    init(category: String? = nil, isShowing: Bool = true, clears: Int = 0, search: ListSearch? = nil,
         add: @escaping () -> Void = {}, open: @escaping (Item) -> Void = { _ in }) {
        (self.isShowing, self.clears, self.search, self.add, self.open) = (isShowing, clears, search, add, open)
        _category = State(initialValue: category)
    }

    var body: some View {
        let shown = sort.sorted(items.filter { category == nil || $0.category == category })
        ListScreen(items: Self.newestFirst(items), shown: shown.count, isShowing: isShowing, search: search, empty: .collection, showsPrices: false, add: add, open: open) {
            filters
        } list: { isShowing in
            Group {
                switch look {
                case .browse: grid(shown, isShowing: isShowing)
                case .byType: ItemBoxes(groups: ItemGroup.byType(shown, splits: category != nil), isShaded: false, isShowing: isShowing, open: open)
                case .byColor: ItemBoxes(groups: ItemGroup.byColor(shown), isShaded: true, isShowing: isShowing, open: open)
                }
            }
            // Another choice starts at the top.
            .id(category)
            .id(sort)
            .id(clears)
        }
        .onChange(of: clears) { (category, look) = (nil, .browse) }
    }

    private func grid(_ items: [Item], isShowing: Bool) -> some View {
        RuledGrid(items: items, minimumWidth: Theme.Size.minimumSquare, height: Theme.Size.squareHeight, isShowing: isShowing) { item in
            Button { open(item) } label: { PictureCell(item: item) }
                .quiet(outlineInside: true)
                .photoMenu(item.orderedImages.first?.shownFile, name: item.name)
        }
    }

    /// By when it was bought, or added when that isn't known. Without either, things go last, in the collection's order.
    static func newestFirst(_ items: [Item]) -> [Item] {
        items.sorted { a, b in
            let (first, second) = (a.dateBought ?? a.dateAdded ?? .distantPast, b.dateBought ?? b.dateAdded ?? .distantPast)
            return first == second ? a.position < b.position : first > second
        }
    }

    private var filters: some View {
        HStack(spacing: 0) {
            FilterMenu(label: "Category", value: category ?? "All", selection: $category) {
                Text("All").tag(String?.none)
                ForEach(Set(items.map(\.category)).subtracting([""]).sorted(), id: \.self) { Text($0).tag(String?.some($0)) }
            }
            FilterDivider()
            FilterMenu(label: "Sort", value: sort.label, selection: $sort) {
                ForEach(CollectionSort.allCases) { Text($0.label).tag($0) }
            }
            FilterDivider()
            FilterMenu(label: "View", value: look.label, selection: $look) {
                ForEach(CollectionLook.allCases) { Text($0.label).tag($0) }
            }
        }
        .filterBarShape()
    }
}

/// A picture with nothing written on it. The name is there for VoiceOver and when it's pointed at.
private struct PictureCell: View {
    let item: Item

    var body: some View {
        Group {
            if let file = item.orderedImages.first?.shownFile {
                StoredImage(file: file).frame(width: Theme.Size.squareImage.width, height: Theme.Size.squareImage.height)
            } else {
                MissingImage().frame(width: Theme.Size.placeholder, height: Theme.Size.placeholder)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: Theme.Size.squareHeight)
        .overlay(alignment: .bottom) { Theme.Colors.ink.frame(height: Theme.Size.line) }
        .contentShape(.rect)
        .help(item.name)
        .accessibilityElement()
        .accessibilityLabel(item.name)
    }
}
