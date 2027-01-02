import MagpieCore
import SwiftData
import SwiftUI

struct CollectionFilter: Hashable {
    /// Nil shows every one.
    var category: String?
    var color: ColorGroup?
    var brand: String?

    func includes(_ item: Item) -> Bool {
        (category == nil || item.category == category) && (brand == nil || item.brand == brand) && (color == nil || item.colorGroup == color)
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
    @State private var filter: CollectionFilter
    @AppStorage("CollectionLook") private var look = CollectionLook.browse

    private let isShowing: Bool
    /// Goes up each time the filters should be cleared, and the view set back to Browse.
    private let clears: Int
    private let search: ListSearch?
    private let add: () -> Void
    private let open: (Item) -> Void

    init(filter: CollectionFilter = CollectionFilter(), isShowing: Bool = true, clears: Int = 0, search: ListSearch? = nil,
         add: @escaping () -> Void = {}, open: @escaping (Item) -> Void = { _ in }) {
        (self.isShowing, self.clears, self.search, self.add, self.open) = (isShowing, clears, search, add, open)
        _filter = State(initialValue: filter)
    }

    var body: some View {
        let items = Self.newestFirst(items)
        let shown = items.filter(filter.includes)
        ListScreen(items: items, shown: shown.count, isShowing: isShowing, search: search, empty: .collection, showsPrices: false, add: add, open: open) {
            filters(items)
        } list: { isShowing in
            Group {
                switch look {
                case .browse: grid(shown, isShowing: isShowing)
                case .byType: ItemBoxes(groups: ItemGroup.byType(shown, splits: filter.category != nil), isShaded: false, isShowing: isShowing, open: open)
                case .byColor: ItemBoxes(groups: ItemGroup.byColor(shown), isShaded: true, isShowing: isShowing, open: open)
                }
            }
            // Another choice starts at the top.
            .id(filter)
            .id(clears)
        }
        .onChange(of: clears) { (filter, look) = (CollectionFilter(), .browse) }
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

    private func filters(_ items: [Item]) -> some View {
        HStack(spacing: 0) {
            FilterMenu(label: "Category", value: filter.category ?? "All", selection: $filter.category) {
                Text("All").tag(String?.none)
                ForEach(Set(items.map(\.category)).subtracting([""]).sorted(), id: \.self) { Text($0).tag(String?.some($0)) }
            }
            FilterDivider()
            FilterMenu(label: "Color", value: filter.color?.label ?? "Any", selection: $filter.color) {
                let used = Set(items.compactMap(\.colorGroup))
                Text("Any").tag(ColorGroup?.none)
                ForEach(ColorGroup.allCases.filter(used.contains)) { Text($0.label).tag(ColorGroup?.some($0)) }
            }
            FilterDivider()
            FilterMenu(label: "Brand", value: filter.brand ?? "Any", selection: $filter.brand) {
                Text("Any").tag(String?.none)
                ForEach(Set(items.map(\.brand)).subtracting([""]).sorted { $0.localizedStandardCompare($1) == .orderedAscending }, id: \.self) { Text($0).tag(String?.some($0)) }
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
