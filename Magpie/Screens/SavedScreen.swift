import MagpieCore
import SwiftData
import SwiftUI

struct ItemFilter: Hashable {
    /// Nil shows every category.
    var category: String?
    var price = PriceBand.any
    /// Nil keeps the collection's own order.
    var priceOrder: PriceOrder?
    var buyIn = BuyIn.anywhere

    /// What the Price control shows: "Any", or "Any, low to high" when sorting is on.
    var priceLabel: String {
        [price.label, priceOrder?.label.lowercased()].compactMap { $0 }.joined(separator: ", ")
    }

    /// Everything, in the order that was chosen. Sorting isn't a filter.
    var cleared: ItemFilter { ItemFilter(priceOrder: priceOrder) }

    func apply(to items: [Item]) -> [Item] {
        let matching = items.filter(includes)
        return priceOrder?.sorted(matching) { $0.price?.usd } ?? matching
    }

    func includes(_ item: Item) -> Bool {
        (category == nil || item.category == category) && price.contains(item.price?.details) && buyIn.includes(item.buyIn)
    }
}

/// Everything saved and not owned, in a ruled grid under three filters. The search takes the filters' place, and covers all of it.
struct SavedScreen: View {
    @Query(filter: #Predicate<Item> { !$0.isOwned }, sort: \Item.position) private var items: [Item]
    @State private var filter: ItemFilter

    private let isShowing: Bool
    private let clears: Int
    private let search: ListSearch?
    private let add: () -> Void
    private let open: (Item) -> Void

    init(filter: ItemFilter = ItemFilter(), isShowing: Bool = true, clears: Int = 0, search: ListSearch? = nil,
         add: @escaping () -> Void = {}, open: @escaping (Item) -> Void = { _ in }) {
        (self.isShowing, self.clears, self.search, self.add, self.open) = (isShowing, clears, search, add, open)
        _filter = State(initialValue: filter)
    }

    var body: some View {
        let shown = filter.apply(to: items)
        ListScreen(items: items, shown: shown.count, isShowing: isShowing, search: search, empty: .saved, add: add, open: open) {
            FilterBar(filter: $filter, categories: Set(items.map(\.category)).subtracting([""]).sorted())
        } list: { isShowing in
            ItemGrid(items: shown, isShowing: isShowing, open: open)
                // A new set of results starts from the top.
                .id(filter)
                .id(clears)
        }
        .onChange(of: clears) { filter = filter.cleared }
    }
}

/// The search that's open over Saved or Collection.
struct ListSearch {
    let text: Binding<String>
    /// Each new number gives the field the keyboard again.
    var focus = 0
    var close: () -> Void = {}
}

/// What Saved and Collection share: filters or the search in a bar at the top, and under it the list, the results or the magpie of an empty one.
struct ListScreen<Filters: View, Content: View>: View {
    /// Everything on this tab, which is what the search covers.
    let items: [Item]
    /// How many of them the filters leave.
    let shown: Int
    /// False while another screen is in front, so VoiceOver skips this one.
    let isShowing: Bool
    /// Nil while the search is closed.
    let search: ListSearch?
    let empty: EmptyList
    var showsPrices = true
    /// Opens the add page.
    let add: () -> Void
    let open: (Item) -> Void
    @ViewBuilder let filters: Filters
    /// Told whether it's the part that's showing.
    @ViewBuilder let list: (Bool) -> Content

    var body: some View {
        // The list stays as it is until something is typed. Then it waits, in its place, under the results.
        let text = search?.text.wrappedValue ?? ""
        let results = text.allSatisfy(\.isWhitespace) ? nil : CollectionSearch.results(for: text, in: items)
        VStack(spacing: 0) {
            // Menus stay reachable by VoiceOver even when hidden, so they're only here while the list is.
            if let search {
                SearchBar(text: search.text, count: results?.count ?? shown, isShowing: isShowing, focus: search.focus, close: search.close)
            } else if isShowing {
                filters.disabled(items.isEmpty)
            } else {
                Color.clear.frame(height: Theme.Size.filterBar)
            }
            if items.isEmpty {
                NothingCollected(title: empty.title, text: search == nil ? empty.text : empty.searchText, button: empty.button, isShowing: isShowing, add: search == nil ? add : nil)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                lists(results: results, text: text)
            }
        }
    }

    private func lists(results: [CollectionSearch.Result]?, text: String) -> some View {
        ZStack {
            Group {
                if shown == 0 { PlaceholderScreen(text: "Nothing matches these filters") } else { list(isShowing && results == nil) }
            }
            .opacity(results == nil ? 1 : 0)
            .allowsHitTesting(results == nil)
            .accessibilityHidden(results != nil)
            if let results {
                if results.isEmpty {
                    NothingFound(isShowing: isShowing)
                } else {
                    ItemGrid(items: results.map(\.item), notes: notes(results), showsPrices: showsPrices, isShowing: isShowing, top: text, open: open)
                }
            }
        }
    }

    private func notes(_ results: [CollectionSearch.Result]) -> [PersistentIdentifier: AttributedString] {
        Dictionary(results.compactMap { result in result.note.map { (result.item.persistentModelID, $0.styled) } }, uniquingKeysWith: { first, _ in first })
    }
}

private struct FilterBar: View {
    @Binding var filter: ItemFilter
    let categories: [String]

    var body: some View {
        HStack(spacing: 0) {
            FilterMenu(label: "Category", value: filter.category ?? "All", selection: $filter.category) {
                Text("All").tag(String?.none)
                ForEach(categories, id: \.self) { Text($0).tag(String?.some($0)) }
            }
            FilterDivider()
            FilterMenu(label: "Price", value: filter.priceLabel, selection: $filter.price) {
                ForEach(PriceBand.allCases) { Text($0.label).tag($0) }
            } more: {
                Divider()
                Section("Sort by") {
                    ForEach(PriceOrder.allCases) { order in
                        // Choosing the checked one turns sorting off.
                        Toggle(order.label, isOn: Binding(
                            get: { filter.priceOrder == order }, set: { filter.priceOrder = $0 ? order : nil }))
                    }
                }
            }
            FilterDivider()
            FilterMenu(label: "Buy in", value: filter.buyIn.label, selection: $filter.buyIn) {
                ForEach(BuyIn.allCases) { Text($0.label).tag($0) }
            }
        }
        .filterBarShape()
    }
}

/// The line between two filters.
struct FilterDivider: View {
    var body: some View { Theme.Colors.ink.frame(width: Theme.Size.line) }
}

extension View {
    /// The height of the bar over the grid, and the line under it, for the filters and the search alike.
    func filterBarShape() -> some View {
        frame(height: Theme.Size.filterBar - Theme.Size.line)
            .overlay(alignment: .bottom) {
                Theme.Colors.ink.frame(height: Theme.Size.line).offset(y: Theme.Size.line)
            }
            .padding(.bottom, Theme.Size.line)
    }
}

struct FilterMenu<Selection: Hashable, Options: View, More: View>: View {
    let label: String
    let value: String
    @Binding var selection: Selection
    @ViewBuilder let options: Options
    @ViewBuilder var more: More
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Menu {
            Picker(label, selection: $selection) { options }
                .pickerStyle(.inline)
                .labelsHidden()
            more
        } label: {
            HStack(spacing: Theme.Space.s) {
                Text(label).foregroundStyle(Theme.Colors.inkSoft)
                Spacer(minLength: 0)
                Text(value).foregroundStyle(isEnabled ? Theme.Colors.ink : Theme.Colors.edge)
                Image(systemName: "chevron.down").font(Theme.Fonts.filterChevron).foregroundStyle(Theme.Colors.inkSoft)
            }
            .font(Theme.Fonts.filter)
            .lineLimit(1)
            .padding(.horizontal, Theme.Space.l)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
            // Without this, VoiceOver reads the label, value and arrow as three buttons.
            .accessibilityElement(children: .combine)
        }
        .menuStyle(.button)
        .quiet(outlineInside: true)
        .menuIndicator(.hidden)
        .accessibilityLabel(label)
        .accessibilityValue(value)
    }
}

extension FilterMenu where More == EmptyView {
    init(label: String, value: String, selection: Binding<Selection>, @ViewBuilder options: () -> Options) {
        self.init(label: label, value: value, selection: selection, options: options, more: { EmptyView() })
    }
}

/// Items with their maker, name and price.
struct ItemGrid: View {
    let items: [Item]
    /// Where each search result matches, for those whose title and brand don't show it.
    var notes: [PersistentIdentifier: AttributedString] = [:]
    var showsPrices = true
    let isShowing: Bool
    /// Going to another value scrolls to the top.
    var top = ""
    let open: (Item) -> Void

    var body: some View {
        let height = Theme.Size.cellHeight + (notes.isEmpty ? 0 : Theme.Size.cellNote)
        RuledGrid(items: items, minimumWidth: Theme.Size.minimumCellWidth, height: height, isShowing: isShowing, top: top) { item in
            Button { open(item) } label: { ItemCell(item: item, note: notes[item.persistentModelID], showsPrice: showsPrices, height: height) }
                .quiet(outlineInside: true)
                .photoMenu(item.orderedImages.first?.shownFile, name: item.name)
        }
    }
}

/// Squares with ink lines between them, as many across as there's room for.
struct RuledGrid<Cell: View>: View {
    let items: [Item]
    let minimumWidth: CGFloat
    let height: CGFloat
    let isShowing: Bool
    /// Going to another value scrolls to the top.
    var top = ""
    @ViewBuilder let cell: (Item) -> Cell
    @State private var place = ScrollPosition()

    var body: some View {
        GeometryReader { proxy in
            let count = max(1, Int(proxy.size.width / minimumWidth))
            let lastRow = (items.count - 1) / count
            // Lines go on past the last row only when the list fills the window, so none run through blank space.
            let fills = CGFloat(lastRow + 1) * height >= proxy.size.height
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: count), spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.persistentModelID) { index, item in
                        cell(item)
                            .overlay(alignment: .trailing) {
                                // No line against the window's edge.
                                if (index + 1) % count != 0 {
                                    Theme.Colors.ink.frame(width: Theme.Size.line)
                                        // The list bounces past its ends. The lines reach on, so they never come away from the filter bar.
                                        .padding(.top, index < count ? -proxy.size.height : 0)
                                        .padding(.bottom, fills && index / count == lastRow ? -proxy.size.height : 0)
                                        .allowsHitTesting(false)
                                        .accessibilityHidden(true)
                                }
                            }
                    }
                }
                .accessibilityHidden(!isShowing)
            }
            .scrollPosition($place)
            .onChange(of: top) { place.scrollTo(edge: .top) }
        }
    }
}

private struct ItemCell: View {
    let item: Item
    let note: AttributedString?
    let showsPrice: Bool
    let height: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            picture.frame(maxWidth: .infinity, maxHeight: .infinity)
                .frame(height: Theme.Size.cellHeight)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: Theme.Space.m) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Theme.Space.s) { maker }.fixedSize()
                        VStack(alignment: .leading, spacing: 1) { maker }
                    }
                    Spacer(minLength: 0)
                    Text(item.name).multilineTextAlignment(.trailing).lineLimit(3)
                }
                .font(Theme.Fonts.caption)
                Spacer()
                if let note {
                    Text(note).font(Theme.Fonts.caption).foregroundStyle(Theme.Colors.inkSoft).lineLimit(2)
                        .padding(.bottom, Theme.Space.xs)
                }
                if showsPrice, let price = item.price {
                    Text(Prices.main(price.details)).font(Theme.Fonts.price)
                }
            }
            .padding(.horizontal, Theme.Space.l)
            .padding(.top, Theme.Space.m)
            .padding(.bottom, Theme.Space.m)
        }
        .foregroundStyle(Theme.Colors.ink)
        .frame(height: height)
        .overlay(alignment: .bottom) { Theme.Colors.ink.frame(height: Theme.Size.line) }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var picture: some View {
        if let file = item.orderedImages.first?.shownFile {
            StoredImage(file: file)
                .frame(width: Theme.Size.cellImage.width, height: Theme.Size.cellImage.height)
                // Centered between the name and the price.
                .offset(y: Theme.Space.m)
        } else {
            MissingImage().frame(width: Theme.Size.placeholder, height: Theme.Size.placeholder)
        }
    }

    @ViewBuilder private var maker: some View {
        if !item.brand.isEmpty { Text(item.brand).lineLimit(2) }
        if item.buyIn.tag != nil { TagLabel(place: item.buyIn) }
    }
}
