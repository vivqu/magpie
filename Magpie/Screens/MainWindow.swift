import MagpieCore
import SwiftUI

struct MainWindow: View {
    enum Screen: Hashable { case explore, all, add }

    @State private var screen = Screen.all
    @State private var openItem: Item?
    @State private var draft: ItemDraft?
    @Environment(\.modelContext) private var context
    /// Where to go once Vivian has decided about unsaved changes.
    @State private var nextScreen: Screen?

    @State private var deleteProblem: String?

    private var isAllShowing: Bool { screen == .all && openItem == nil }

    var body: some View {
        VStack(spacing: 0) {
            (isAllShowing ? Theme.Colors.ink : Theme.Colors.line).frame(height: Theme.Size.line)
            ZStack {
                // Stays in place under an open item, so going back keeps the filters and the scroll position.
                AllScreen { openItem = $0 }
                    .opacity(isAllShowing ? 1 : 0)
                    .allowsHitTesting(isAllShowing)
                    .accessibilityHidden(!isAllShowing)
                if let draft {
                    EditPage(draft: draft, finish: { finish(draft) }, delete: { delete(draft) }, open: { open($0, from: draft) })
                        .id(ObjectIdentifier(draft))
                } else if let openItem {
                    ItemPage(item: openItem, goBack: { self.openItem = nil }, edit: { draft = ItemDraft(openItem) })
                        .id(openItem.persistentModelID)
                } else if screen == .explore {
                    PlaceholderScreen(text: "Explore comes in milestone 4.")
                } else if screen == .add {
                    AddPage(addLink: { add(link: $0) }, addPhoto: { photo in Task { await add(photo: photo) } })
                }
            }
        }
        .background(Theme.Colors.paper)
        .alert("Couldn’t delete the item", isPresented: Binding(get: { deleteProblem != nil }, set: { if !$0 { deleteProblem = nil } })) {
            Button("OK") {}
        } message: {
            Text(deleteProblem ?? "")
        }
        .toolbar { header }
        .toolbarBackground(Theme.Colors.paper, for: .windowToolbar)
        .toolbarBackgroundVisibility(.visible, for: .windowToolbar)
        .confirmationDialog(
            draft?.isNew == true ? "Save this item?" : "Save your changes?", isPresented: Binding(get: { nextScreen != nil }, set: { if !$0 { nextScreen = nil } })
        ) {
            Button("Save") { if draft?.save() == true { leave() } }
            Button("Don’t save", role: .destructive) {
                draft?.discard()
                leave()
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func add(link: String) {
        let new = ItemDraft(newIn: context, link: link)
        new.startReading()
        draft = new
    }

    private func add(photo: Data) async {
        let new = ItemDraft(newIn: context)
        draft = new
        await new.add(photo)
    }

    /// After Save or Cancel. A new item that was saved opens on its own page.
    private func finish(_ draft: ItemDraft) {
        if draft.isNew {
            screen = .all
            openItem = draft.item
        }
        self.draft = nil
        Task { try? await PriceConverter.run(in: context, rate: ShopReader.live.rate) }
    }

    private func open(_ item: Item, from draft: ItemDraft) {
        draft.discard()
        self.draft = nil
        screen = .all
        openItem = item
    }

    /// Closes the item's pages before it goes, so nothing on screen is left showing it.
    private func delete(_ draft: ItemDraft) {
        draft.discard()
        self.draft = nil
        openItem = nil
        screen = .all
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

    private func leave() {
        if let nextScreen { screen = nextScreen }
        nextScreen = nil
        openItem = nil
        draft = nil
    }

    @ToolbarContentBuilder private var header: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            HStack(spacing: Theme.Space.xxl) {
                tab("Explore", .explore)
                tab("All", .all)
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
            .buttonStyle(.plain)
            .accessibilityLabel("Add an item")
        }
        .sharedBackgroundVisibility(.hidden)
    }

    private func tab(_ title: String, _ target: Screen) -> some View {
        let isSelected = screen == target && openItem == nil
        return Button { go(to: target) } label: {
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
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Stands in for a screen that hasn't been built yet.
struct PlaceholderScreen: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Theme.Fonts.body)
            .foregroundStyle(Theme.Colors.inkSoft)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
