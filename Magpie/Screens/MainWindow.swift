import MagpieCore
import SwiftUI

struct MainWindow: View {
    enum Screen: Hashable { case explore, saved, collection, add }

    /// Told how much of the first screen has loaded, from 0 to 1.
    var progress: (Double) -> Void = { _ in }
    /// For tests.
    var startsOn = Screen.explore
    /// For tests. Items already open, the one in front last.
    var startsInside: [Item] = []
    /// For tests.
    var startsFiltered: (saved: ItemFilter, collection: CollectionFilter) = (ItemFilter(), CollectionFilter())

    @State private var screen = Screen.explore
    /// Saved and Collection are built the first time they're opened.
    @State private var opened: Set<Screen> = []
    /// How often each tab was clicked while its page was showing. That clears the filters and goes to the top.
    @State private var clicksAgain: [Screen: Int] = [:]
    /// The open item last, after the ones it was reached from. Back goes through them.
    @State private var trail: [Item] = []
    /// Moves the open item's page with a swipe back.
    @State private var slide = Slide()
    @State private var draft: ItemDraft?
    /// The saved item in the "I bought it" sheet.
    @State private var bought: ItemDraft?
    @State private var isSearching = false
    @State private var searchText = ""
    /// Goes up each time the search field should get the keyboard.
    @State private var searchFocus = 0
    /// The open item, and the ones before it, from when the search was opened.
    @State private var trailBeforeSearch: [Item] = []
    @State private var find = NewFind()
    @Environment(\.modelContext) private var context
    /// Where to go once the user has decided about unsaved changes.
    @State private var nextScreen: Screen?

    @State private var deleteProblem: String?

    private var openItem: Item? {
        get { trail.last }
        nonmutating set { trail = newValue.map { [$0] } ?? [] }
    }

    private func isShowing(_ target: Screen) -> Bool { screen == target && openItem == nil }
    private var isListShowing: Bool { isShowing(.saved) || isShowing(.collection) }
    private var isExploreShowing: Bool { screen == .explore && openItem == nil && draft == nil }

    /// Seen behind an item's page that's being swiped away.
    private func isUnderSwipe(_ target: Screen) -> Bool { slide.isActive && screen == target && trail.count == 1 && draft == nil }

    /// Only on Saved and Collection, and on the items opened from them.
    static func canSearch(on screen: Screen, hasForm: Bool) -> Bool { (screen == .saved || screen == .collection) && !hasForm }
    private var canSearch: Bool { Self.canSearch(on: screen, hasForm: draft != nil) }

    var body: some View {
        VStack(spacing: 0) {
            // The same on every screen, so it doesn't change color on the way from one to another.
            Theme.Colors.line.frame(height: Theme.Size.line)
            screens
        }
        .background(Theme.Colors.paper)
        // The cursor and selected text are ink. The outline in Pieces shows what has the keyboard.
        .tint(Theme.Colors.ink)
        .focusEffectDisabled()
        #if DEBUG
        .onAppear {
            screen = SpeedTest.startsOn ?? startsOn
            if !startsInside.isEmpty { trail = startsInside }
        }
        #endif
        .onChange(of: screen) { opened.insert(screen) }
        .onChange(of: draft != nil || bought != nil, initial: true) { OpenWork.form.set(draft != nil || bought != nil) }
        .sheet(item: Binding(get: { bought }, set: { if $0 == nil { closeBought() } })) { bought in
            BoughtSheet(draft: bought, finish: { finish(bought) }, cancel: closeBought)
        }
        .onChange(of: find.isEmpty, initial: true) { OpenWork.addPage.set(!find.isEmpty) }
        .alert("Couldn’t delete the item", isPresented: Binding(get: { deleteProblem != nil }, set: { if !$0 { deleteProblem = nil } })) {
            Button("OK") {}
        } message: {
            Text(deleteProblem ?? "")
        }
        .focusedSceneValue(\.findItems, searchAction)
        .background { controlF }
        .toolbar { header }
        .toolbarBackground(Theme.Colors.paper, for: .windowToolbar)
        .toolbarBackgroundVisibility(.visible, for: .windowToolbar)
        .confirmationDialog(
            draft?.isNew == true ? "Save this item?" : "Save your changes?", isPresented: Binding(get: { nextScreen != nil }, set: { if !$0 { nextScreen = nil } })
        ) {
            Button("Save") {
                guard let draft, draft.save() else { return }
                if draft.isNew { find.clear() }
                findRelated(for: draft)
                leave()
            }
            Button("Don’t save", role: .destructive) {
                draft?.discard()
                leave()
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var screens: some View {
        ZStack {
            // Stays in place under an open item, so going back keeps the filters and the scroll position.
            ExploreScreen(isShowing: isExploreShowing, clicks: clicksAgain[.explore, default: 0], open: { openItem = $0 }, add: { go(to: .add) }, progress: progress)
                .showing(isExploreShowing, isUnder: isUnderSwipe(.explore))
            if opened.contains(.saved) {
                let (isShowing, isUnder) = (isShowing(.saved) && draft == nil, isUnderSwipe(.saved))
                SavedScreen(filter: startsFiltered.saved, isShowing: isShowing || isUnder, clears: clicksAgain[.saved, default: 0], search: search(on: .saved), add: { go(to: .add) }) { openItem = $0 }
                    .showing(isShowing, isUnder: isUnder)
            }
            if opened.contains(.collection) {
                let (isShowing, isUnder) = (isShowing(.collection) && draft == nil, isUnderSwipe(.collection))
                CollectionScreen(filter: startsFiltered.collection, isShowing: isShowing || isUnder, clears: clicksAgain[.collection, default: 0], search: search(on: .collection), add: { go(to: .add) }) { openItem = $0 }
                    .showing(isShowing, isUnder: isUnder)
            }
            if let draft {
                EditPage(draft: draft, finish: { finish(draft) }, delete: { delete(draft) }, open: { open($0, from: draft) })
                    .id(ObjectIdentifier(draft))
            } else if !trail.isEmpty {
                // During a swipe, the item under the open one shows too. It's the same page after going back, so its photos stay.
                ForEach(Array(trail.enumerated()).suffix(slide.isActive ? 2 : 1), id: \.offset) { place, item in
                    let isOnTop = place == trail.count - 1
                    ItemPage(item: item, goBack: goBack, edit: edit,
                             buy: item.isOwned ? nil : { bought = ItemDraft(item) }, open: { trail.append($0) })
                        .id(item.persistentModelID)
                        .modifier(Slid(slide: slide, isOnTop: isOnTop))
                        .allowsHitTesting(isOnTop)
                        .accessibilityHidden(!isOnTop)
                }
            } else if screen == .add {
                AddPage(find: find) { start(link: $0) }
            }
        }
        // Not in a form, where a swipe could lose what was typed.
        .background(SwipeBackListener(isOn: openItem != nil && draft == nil && bought == nil, slide: slide, goBack: goBack))
        // A tab, a shortcut or a form in the middle of a swipe.
        .onChange(of: trail.map(\.persistentModelID)) { slide.reset() }
        .onChange(of: draft != nil || bought != nil) { slide.reset() }
    }

    /// To the item this one was opened from, or the page under it.
    private func goBack() {
        if !trail.isEmpty { trail.removeLast() }
    }

    /// Always the open item. During a swipe, Command-E may come from the page under it.
    private func edit() {
        if let openItem { draft = ItemDraft(openItem) }
    }

    /// Goes on from the first add page. What's there stays until the item is saved.
    private func start(link: String?) {
        let new = ItemDraft(newIn: context, link: link ?? "", isOwned: find.isOwned)
        let photos = find.photos.map { ItemDraft.NewPhoto(data: $0.data, original: $0.original?.data) }
        if link != nil { new.startReading(adding: photos) } else { Task { await new.add(photos) } }
        draft = new
    }

    /// Goes on by itself after the save, so nothing waits for it.
    private func findRelated(for draft: ItemDraft) {
        guard RelatedFinder.isOn, draft.isNew, let item = draft.item else { return }
        Task { await RelatedFinder.run(for: item, in: context) }
    }

    /// The tab an item is on.
    private static func tab(of item: Item?) -> Screen { item?.isOwned == true ? .collection : .saved }

    /// Goes to a tab. A search belongs to the tab it was opened on, so it closes when that's another one.
    private func show(_ target: Screen) {
        if target != screen { (isSearching, searchText, trailBeforeSearch) = (false, "", []) }
        screen = target
    }

    /// After Save or Cancel. What was saved is on its own page, under its tab.
    private func finish(_ draft: ItemDraft) {
        if draft.isNew {
            show(Self.tab(of: draft.item))
            openItem = draft.item
            if draft.item != nil { find.clear() }
            findRelated(for: draft)
        } else if draft.hasMoved {
            show(Self.tab(of: draft.item))
            openItem = draft.item
        }
        (self.draft, bought) = (nil, nil)
        Task { try? await PriceConverter.run(in: context, rate: ShopReader.live.rate) }
    }

    private func closeBought() {
        bought?.discard()
        bought = nil
    }

    private func open(_ item: Item, from draft: ItemDraft) {
        draft.discard()
        // That link is dealt with. Photos that came with it stay on the add page.
        find.link = ""
        self.draft = nil
        show(Self.tab(of: item))
        openItem = item
    }

    /// Closes the item's pages before it goes, so nothing on screen is left showing it.
    private func delete(_ draft: ItemDraft) {
        draft.discard()
        self.draft = nil
        openItem = nil
        // After deleting a search result, the other results are still there.
        trailBeforeSearch = []
        show(Self.tab(of: draft.item))
        do { try draft.item?.delete() } catch { deleteProblem = error.localizedDescription }
    }

    private func go(to target: Screen) {
        if let draft, draft.hasChanges {
            nextScreen = target
        } else {
            draft?.discard()
            nextScreen = target
            leave()
        }
    }

    private func search(on target: Screen) -> ListSearch? {
        isSearching && screen == target ? ListSearch(text: $searchText, focus: searchFocus, close: closeSearch) : nil
    }

    /// Nil where there's no search.
    private var searchAction: (() -> Void)? { canSearch ? { showSearch() } : nil }

    /// Opens the search, or goes back to its results from an item. The field always gets the keyboard, with its text selected.
    private func showSearch() {
        searchFocus += 1
        if !isSearching { (isSearching, searchText, trailBeforeSearch) = (true, "", trail) }
        trail = []
    }

    /// Control-F as well as Command-F. It's gone while a form is open, so there it still moves the cursor.
    @ViewBuilder private var controlF: some View {
        if canSearch {
            Button("Find", action: showSearch).keyboardShortcut("f", modifiers: .control).focusable(false).opacity(0).accessibilityHidden(true)
        } else if screen == .explore, draft == nil {
            // Both do nothing on Explore. Without these, the Mac would beep.
            Group {
                Button("") {}.keyboardShortcut("f", modifiers: .control)
                Button("") {}.keyboardShortcut("f", modifiers: .command)
            }
            .focusable(false).opacity(0).accessibilityHidden(true)
        }
    }

    /// Back to where it was opened.
    private func closeSearch() {
        trail = trailBeforeSearch
        (isSearching, searchText, trailBeforeSearch) = (false, "", [])
    }

    private func leave() {
        (isSearching, searchText, trailBeforeSearch) = (false, "", [])
        // Nothing on the add page yet, so it starts with what fits the tab.
        if nextScreen == .add, screen != .add, find.isEmpty { find.isOwned = screen == .collection }
        if let nextScreen { screen = nextScreen }
        nextScreen = nil
        openItem = nil
        draft = nil
    }

    @ToolbarContentBuilder private var header: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            HStack(spacing: Theme.Space.xxl) {
                tab("Explore", .explore)
                tab("Saved", .saved)
                tab("Collection", .collection)
            }
        }
        .sharedBackgroundVisibility(.hidden)
        ToolbarItem(placement: .primaryAction) {
            Button { go(to: .add) } label: {
                Image(systemName: "plus")
                    .font(Theme.Fonts.plusIcon)
                    .foregroundStyle(Theme.Colors.ink)
                    .frame(width: Theme.Space.xxl, height: Theme.Space.xxl)
                    .contentShape(.rect)
            }
            .quiet()
            .accessibilityLabel("Add an item")
        }
        .sharedBackgroundVisibility(.hidden)
    }

    private func tab(_ title: String, _ target: Screen) -> some View {
        let isSelected = screen == target && openItem == nil
        return Button {
            if isShowing(target), draft == nil, !isSearching { clicksAgain[target, default: 0] += 1 } else { go(to: target) }
        } label: {
            // The hidden bold copy keeps the tabs from shifting when the selection changes.
            Text(title).font(Theme.Fonts.controlSelected).hidden()
                .overlay {
                    Text(title)
                        .font(isSelected ? Theme.Fonts.controlSelected : Theme.Fonts.control)
                        .foregroundStyle(isSelected ? Theme.Colors.ink : Theme.Colors.inkSoft)
                        .fixedSize()
                }
                .padding(.vertical, Theme.Space.s)
                .contentShape(.rect)
        }
        .quiet()
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private extension View {
    /// Hides a screen without losing its place.
    /// `isUnder` is for one that's only seen behind a page being swiped away.
    func showing(_ isShowing: Bool, isUnder: Bool) -> some View {
        opacity(isShowing || isUnder ? 1 : 0).allowsHitTesting(isShowing).accessibilityHidden(!isShowing)
    }
}

/// Fills a screen that has nothing to show.
struct PlaceholderScreen: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Theme.Fonts.body)
            .foregroundStyle(Theme.Colors.inkSoft)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
