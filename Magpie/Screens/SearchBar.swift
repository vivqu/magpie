import AppKit
import SwiftUI

/// The search field, in place of the filter bar on Saved and Collection and exactly as high, so nothing under it moves.
struct SearchBar: View {
    @Binding var text: String
    /// How many items show under it.
    let count: Int
    /// False while an item is open in front. The bar keeps its text, but not the keyboard.
    let isShowing: Bool
    /// Each new number gives the field the keyboard again.
    var focus = 0
    let close: () -> Void

    private var countText: String { "\(count) item\(count == 1 ? "" : "s")" }

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            TextField("Search your collection", text: $text, prompt: Text("Search your collection").foregroundStyle(Theme.Colors.inkSoft))
                .labelsHidden()
                .textFieldStyle(.plain)
                .foregroundStyle(Theme.Colors.ink)
                .background { FieldFocus(request: isShowing ? focus : nil) }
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
        // Once typing pauses, so VoiceOver isn't interrupted by every letter.
        .task(id: "\(text) \(isShowing)") {
            guard isShowing, !text.isEmpty, (try? await Task.sleep(for: .milliseconds(600))) != nil else { return }
            AccessibilityNotification.Announcement(count == 0 ? NothingFound.text : countText).post()
        }
    }

    private func escape() { if text.isEmpty { close() } else { text = "" } }
}

/// Gives the text field in front of it the keyboard, with its text selected, for every new request. Nil takes it away.
/// SwiftUI's own focus can be lost when it's asked for before the field is in the window, so this waits for the field.
private struct FieldFocus: NSViewRepresentable {
    let request: Int?

    func makeNSView(context: Context) -> Finder { Finder() }
    func updateNSView(_ view: Finder, context: Context) { view.request = request }

    final class Finder: NSView {
        var request: Int? { didSet { if request != oldValue { start() } } }
        private var task: Task<Void, Never>?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil { task?.cancel() } else { start() }
        }

        private func start() {
            task?.cancel()
            guard request != nil else {
                if let field, field.currentEditor() != nil { window?.makeFirstResponder(nil) }
                return
            }
            task = Task { [weak self] in
                // Until it has held for a moment, because closing a menu or changing screens can move it again.
                var held = 0
                for _ in 0..<40 where held < 3 {
                    guard let self, !Task.isCancelled else { return }
                    held = take() ? held + 1 : 0
                    try? await Task.sleep(for: .milliseconds(25))
                }
            }
        }

        /// True when the field had the keyboard already.
        private func take() -> Bool {
            guard let field, field.isEnabled else { return false }
            if let editor = field.currentEditor(), selectedRequest == request {
                cursor = editor.selectedRange
                return true
            }
            if field.currentEditor() == nil { window?.makeFirstResponder(field) }
            guard let editor = field.currentEditor() else { return false }
            if selectedRequest != request {
                editor.selectAll(nil)
                selectedRequest = request
            } else {
                // Taking the keyboard back selects everything, which the next letter would type over.
                editor.selectedRange = cursor
            }
            cursor = editor.selectedRange
            return false
        }
        /// So text is selected once for each request, and not again under someone who's typing.
        private var selectedRequest: Int?
        private var cursor = NSRange()

        private var field: NSTextField? {
            guard let content = window?.contentView else { return nil }
            let place = convert(bounds, to: nil)
            func find(_ view: NSView) -> NSTextField? {
                if let field = view as? NSTextField, field.isEditable, field.convert(field.bounds, to: nil).contains(CGPoint(x: place.midX, y: place.midY)) { return field }
                for view in view.subviews { if let field = find(view) { return field } }
                return nil
            }
            return find(content)
        }
    }
}

extension FocusedValues {
    /// Opens the search. Nil anywhere but on Saved and Collection.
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
