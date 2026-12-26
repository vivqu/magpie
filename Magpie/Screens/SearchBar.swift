import SwiftUI

/// The search field, in place of the filter bar on All and exactly as high, so nothing under it moves.
struct SearchBar: View {
    @Binding var text: String
    /// How many items show under it.
    let count: Int
    /// False while an item is open in front. The bar keeps its text, but not the keyboard.
    let isShowing: Bool
    let close: () -> Void
    @FocusState private var isFocused: Bool

    private var countText: String { "\(count) item\(count == 1 ? "" : "s")" }

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            TextField("Search your collection", text: $text, prompt: Text("Search your collection").foregroundStyle(Theme.Colors.inkSoft))
                .labelsHidden()
                .textFieldStyle(.plain)
                .foregroundStyle(Theme.Colors.ink)
                .focused($isFocused)
                .accessibilityLabel("Search your collection")
                .onKeyPress(.escape) {
                    escape()
                    return .handled
                }
            Text(countText).monospacedDigit().foregroundStyle(Theme.Colors.inkSoft)
                .fixedSize()
            Button(action: close) {
                Image(systemName: "xmark").font(Theme.Fonts.closeIcon).foregroundStyle(Theme.Colors.ink)
                    .frame(width: Theme.Size.filterBar)
                    .frame(maxHeight: .infinity)
                    .contentShape(.rect)
            }
            .quiet(outlineInside: true)
            .help("Close search")
            .accessibilityLabel("Close search")
        }
        .font(Theme.Fonts.filter)
        .lineLimit(1)
        // The text starts where the first filter's label does.
        .padding(.leading, Theme.Space.l)
        .filterBarShape()
        .disabled(!isShowing)
        .onExitCommand(perform: escape)
        .onChange(of: isShowing, initial: true) { isFocused = isShowing }
        // Once typing pauses, so VoiceOver isn't interrupted by every letter.
        .task(id: "\(text) \(isShowing)") {
            guard isShowing, !text.isEmpty, (try? await Task.sleep(for: .milliseconds(600))) != nil else { return }
            AccessibilityNotification.Announcement(count == 0 ? "Nothing matches" : countText).post()
        }
    }

    private func escape() { if text.isEmpty { close() } else { text = "" } }
}

extension FocusedValues {
    /// Opens or closes the search. Nil anywhere but on All.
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
