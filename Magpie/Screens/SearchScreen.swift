import SwiftData
import SwiftUI

/// The search line with the whole collection under it, narrowed as Vivian types.
struct SearchScreen: View {
    @Binding var text: String
    /// False while an item is open in front. The results keep their place.
    let isShowing: Bool
    let close: () -> Void
    let open: (Item) -> Void
    @Query(sort: \Item.position) private var items: [Item]
    @FocusState private var isFocused: Bool

    var body: some View {
        let results = CollectionSearch.results(for: text, in: items)
        let count = "\(results.count) item\(results.count == 1 ? "" : "s")"
        VStack(spacing: 0) {
            // Behind an open item, it doesn't keep the keyboard.
            line(count).disabled(!isShowing)
            if results.isEmpty {
                PlaceholderScreen(text: items.isEmpty ? "Nothing here yet" : "Nothing matches")
            } else {
                ItemGrid(items: results.map(\.item), notes: notes(results), isShowing: isShowing, top: text, open: open)
            }
        }
        .background(Theme.Colors.paper)
        .onExitCommand(perform: escape)
        .onChange(of: isShowing, initial: true) { isFocused = isShowing }
        // Once typing pauses, so VoiceOver isn't interrupted by every letter.
        .task(id: "\(text) \(isShowing)") {
            guard isShowing, !text.isEmpty, (try? await Task.sleep(for: .milliseconds(600))) != nil else { return }
            AccessibilityNotification.Announcement(results.isEmpty ? "Nothing matches" : count).post()
        }
    }

    private func notes(_ results: [CollectionSearch.Result]) -> [PersistentIdentifier: AttributedString] {
        Dictionary(results.compactMap { result in result.note.map { (result.item.persistentModelID, $0.styled) } }, uniquingKeysWith: { first, _ in first })
    }

    private func line(_ count: String) -> some View {
        HStack(spacing: Theme.Space.l) {
            TextField("Search your collection", text: $text, prompt: Text("Search your collection").foregroundStyle(Theme.Colors.inkSoft))
                .labelsHidden()
                .textFieldStyle(.plain)
                .font(Theme.Fonts.search)
                .foregroundStyle(Theme.Colors.ink)
                .focused($isFocused)
                .accessibilityLabel("Search your collection")
                .onKeyPress(.escape) {
                    escape()
                    return .handled
                }
            Text(count).font(Theme.Fonts.caption).monospacedDigit().foregroundStyle(Theme.Colors.inkSoft)
                .fixedSize()
            Button(action: close) {
                Image(systemName: "xmark").font(Theme.Fonts.closeIcon).foregroundStyle(Theme.Colors.ink)
                    .frame(width: Theme.Size.button, height: Theme.Size.button)
                    .contentShape(.rect)
            }
            .quiet()
            .help("Close search")
            .accessibilityLabel("Close search")
            // Lines the × up with the plus button above it.
            .padding(.trailing, -Theme.Space.m)
        }
        .padding(.horizontal, Theme.Space.xl)
        .frame(height: Theme.Size.searchLine - Theme.Size.line)
        .overlay(alignment: .bottom) { Theme.Colors.ink.frame(height: Theme.Size.line).offset(y: Theme.Size.line) }
        .padding(.bottom, Theme.Size.line)
    }

    private func escape() { if text.isEmpty { close() } else { text = "" } }
}

extension FocusedValues {
    /// Opens or closes the search. Nil where there isn't one, such as in Edit.
    @Entry var findItems: (() -> Void)?
}

/// Edit > Find.
struct FindCommand: Commands {
    @FocusedValue(\.findItems) private var find

    var body: some Commands {
        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Find") { find?() }
                .keyboardShortcut("f")
                .disabled(find == nil)
        }
    }
}
