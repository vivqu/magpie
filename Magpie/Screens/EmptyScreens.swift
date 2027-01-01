import MagpieCore
import SwiftData
import SwiftUI

/// The magpie and a few words, on every screen of an empty collection.
struct NothingCollected: View {
    var title = NothingFound.text
    let text: String
    var button = "Add your first find"
    var isShowing = true
    /// Opens the add page. Without it, there's no button.
    var add: (() -> Void)?

    var body: some View {
        VStack(spacing: 0) {
            WaitingMagpie(isShowing: isShowing)
            Text(title).font(Theme.Fonts.body).foregroundStyle(Theme.Colors.ink)
                .padding(.top, Theme.Space.l)
                .accessibilityAddTraits(.isHeader)
            Text(text).font(Theme.Fonts.caption).foregroundStyle(Theme.Colors.inkSoft)
                .padding(.top, Theme.Space.xs)
            if let add {
                Button(button, action: add).buttonStyle(OutlineButtonStyle())
                    .padding(.top, Theme.Space.xl)
            }
        }
    }
}

/// The words on an empty tab.
struct EmptyList {
    let title, text, searchText, button: String

    static let saved = EmptyList(title: "Nothing saved yet.", text: "Everything you save shows up here, with filters for category, price and where to buy it.",
                                 searchText: "There is nothing to search until you save something.", button: "Add your first find")
    static let collection = EmptyList(title: "Nothing collected yet.", text: "Everything you own shows up here, once you add it or buy something you saved.",
                                      searchText: "There is nothing to search until you add something you own.", button: "Add something you own")
}

/// Explore while there are no items: how to start, and how to bring in a list. What an import finds takes the list part's place.
struct EmptyExplore: View {
    var isShowing = true
    var add: () -> Void = {}
    @State var list = ListImport()
    @State private var place = ScrollPosition()
    @Environment(\.modelContext) private var context

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                Steady(room: proxy.size.height) {
                    NothingCollected(text: "Paste a link or drop a photo to save the first thing you find.", isShowing: isShowing, add: add)
                    section { ListInvitation(list: list) }.hidden()
                    section {
                        if let issue = list.issue { IssueDetails(issue: issue, list: list) } else { ListInvitation(list: list) }
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollPosition($place)
        }
        // In a small window, the end of a long result is where its buttons are.
        .onChange(of: list.issue) { if list.issue == nil { place.scrollTo(edge: .top) } else { place.scrollTo(edge: .bottom) } }
        .asksBeforeAdding(list)
    }

    private func section(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            RowLine().padding(.bottom, Theme.Space.xxl)
            content()
        }
        .frame(width: Theme.Size.importColumn)
        .padding(.top, Theme.Size.button)
    }

    /// Centers the first view with the second under it, then puts the third where the second would be.
    /// So nothing moves when the third is another height.
    private struct Steady: Layout {
        let room: CGFloat

        private func places(_ subviews: Subviews) -> (top: CGFloat, first: CGSize, last: CGSize) {
            let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
            return (max(Theme.Space.xl, (room - sizes[0].height - sizes[1].height) / 2), sizes[0], sizes[2])
        }

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let (top, first, last) = places(subviews)
            return CGSize(width: max(first.width, last.width), height: max(room, top + first.height + last.height + Theme.Space.xl))
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            let (top, first, _) = places(subviews)
            subviews[0].place(at: CGPoint(x: bounds.midX, y: bounds.minY + top), anchor: .top, proposal: .unspecified)
            for view in subviews.dropFirst() {
                view.place(at: CGPoint(x: bounds.midX, y: bounds.minY + top + first.height), anchor: .top, proposal: .unspecified)
            }
        }
    }
}

/// How to bring in a list with Claude's help.
private struct ListInvitation: View {
    let list: ListImport
    @Environment(\.modelContext) private var context

    private static let text: AttributedString = {
        var link = AttributedString(Guide.name)
        link.link = URL(string: "magpie-guide:")
        link.foregroundColor = Theme.Colors.ink
        link.underlineStyle = .single
        return "Give this to Claude along with your list, in any form. Then import the file it makes. If Claude can’t open the folder, attach " + link + " too."
    }()

    var body: some View {
        ImportSection(title: "Already have a list?", text: Self.text, note: list.status.isEmpty ? "Importing only adds items. It never changes ones you have." : list.status) {
            PromptBox(prompt: ImportIssue.makeAFile)
        } buttons: {
            Button("Import CSV…") { list.choose(context) }.buttonStyle(OutlineButtonStyle(height: Theme.Size.smallButton))
        }
        .environment(\.openURL, OpenURLAction { _ in
            Guide.showInFinder()
            return .handled
        })
    }
}

/// What's wrong with a file, and what to do about it. The same on Explore and in Settings.
struct IssueDetails: View {
    let issue: ImportIssue
    let list: ListImport
    /// In a sheet, there has to be a way out of every result.
    var isInSheet = false
    @Environment(\.modelContext) private var context

    var body: some View {
        ImportSection(title: issue.title, text: AttributedString(issue.text), note: note) {
            if let prompt = issue.prompt {
                PromptBox(prompt: prompt)
            } else if case .someRows(let found) = issue.kind {
                BadRows(rows: found.failures)
            }
        } buttons: {
            if case .someRows(let found) = issue.kind {
                Button(found.new.isEmpty ? "Close" : "Cancel") { list.issue = nil }.buttonStyle(SmallTextButtonStyle())
                if !found.new.isEmpty {
                    Button("Add \(count(found.new.count, "item"))") { list.add(found, to: context) }.buttonStyle(OutlineButtonStyle(height: Theme.Size.smallButton))
                }
            } else {
                if isInSheet { Button("Cancel") { list.issue = nil }.buttonStyle(SmallTextButtonStyle()) }
                Button("Choose another file…") { list.choose(context) }.buttonStyle(OutlineButtonStyle(height: Theme.Size.smallButton))
            }
        }
    }

    private var note: String {
        guard case .someRows(let found) = issue.kind else { return "Nothing was added." }
        return "You can fix \(found.failures.count == 1 ? "this row" : "these rows") and import the file again. Items you already have are skipped."
    }
}

/// An import's result in Settings.
struct IssueSheet: View {
    let issue: ImportIssue
    let list: ListImport

    var body: some View {
        IssueDetails(issue: issue, list: list, isInSheet: true)
            .frame(width: Theme.Size.importColumn)
            .padding(Theme.Space.xxl)
            .background(Theme.Colors.paper)
            .tint(Theme.Colors.ink)
            .onExitCommand { list.issue = nil }
    }
}

/// A title, a line of text, something in a box, and a row with a note and buttons.
private struct ImportSection<Content: View, Buttons: View>: View {
    let title: String
    let text: AttributedString
    let note: String
    @ViewBuilder let content: Content
    @ViewBuilder let buttons: Buttons

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(Theme.Fonts.body).foregroundStyle(Theme.Colors.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(text).font(Theme.Fonts.caption).foregroundStyle(Theme.Colors.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Theme.Space.xs)
            content.padding(.vertical, Theme.Space.m)
            HStack(spacing: Theme.Space.xl) {
                Text(note).font(Theme.Fonts.caption).foregroundStyle(Theme.Colors.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                HStack(spacing: Theme.Space.s) { buttons }.fixedSize()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Words for Claude, with a button that copies them.
private struct PromptBox: View {
    let prompt: String
    @State private var copies = 0
    @State private var isCopied = false

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.l) {
            Text(prompt).font(Theme.Fonts.prompt).lineSpacing(Theme.Size.promptLeading).foregroundStyle(Theme.Colors.ink)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, Theme.Space.m)
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(prompt, forType: .string)
                (copies, isCopied) = (copies + 1, true)
                AccessibilityNotification.Announcement("Copied").post()
            } label: {
                // The longer word keeps the button's width.
                Text("Copied").hidden().overlay { Text(isCopied ? "Copied" : "Copy") }
            }
            .buttonStyle(OutlineButtonStyle(height: Theme.Size.copyButton))
            .accessibilityLabel("Copy the text for Claude")
            .padding(.top, Theme.Space.s)
        }
        .padding(.leading, Theme.Space.l)
        .padding(.trailing, Theme.Space.s)
        .border(Theme.Colors.ink, width: Theme.Size.line)
        .task(id: copies) {
            guard copies > 0, (try? await Task.sleep(for: .seconds(2))) != nil else { return }
            isCopied = false
        }
    }
}

/// The rows that can't be read, each with its number and the reason. It scrolls when there are more than fit.
private struct BadRows: View {
    let rows: [CatalogFailure]
    @State private var scrolled = Scrolled()

    private struct Scrolled: Equatable { var offset: CGFloat = 0, content: CGFloat = 0 }

    var body: some View {
        Group {
            if rows.count <= 4 {
                VStack(spacing: 0) { list }
            } else {
                ScrollView { LazyVStack(spacing: 0) { list } }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollIndicators(.never)
                    .onScrollGeometryChange(for: Scrolled.self) { Scrolled(offset: $0.contentOffset.y, content: $0.contentSize.height) } action: { scrolled = $1 }
                    .overlay(alignment: .topTrailing) { bar }
                    .frame(height: Theme.Size.badRows)
            }
        }
        .padding(Theme.Size.line)
        .border(Theme.Colors.ink, width: Theme.Size.line)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Rows that can’t be read")
    }

    private var list: some View {
        ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
            VStack(spacing: 0) {
                if index > 0 { RowLine() }
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text("Row \(String(row.row))").foregroundStyle(Theme.Colors.inkSoft).monospacedDigit()
                        .frame(width: Theme.Size.rowNumber, alignment: .leading)
                    Text(row.reason).foregroundStyle(Theme.Colors.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(Theme.Fonts.caption)
                .padding(.vertical, Theme.Space.m - Theme.Size.outline)
                .accessibilityElement(children: .combine)
            }
            .padding(.horizontal, Theme.Space.l)
        }
    }

    /// Like the one beside the matches for a related item: it stays while there's more than fits.
    @ViewBuilder private var bar: some View {
        if let bar = MatchList.bar(content: scrolled.content, height: Theme.Size.badRows, offset: scrolled.offset) {
            Capsule().fill(Theme.Colors.inkSoft)
                .frame(width: Theme.Size.matchBar, height: bar.length)
                .offset(x: -Theme.Size.outline, y: bar.start)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

private struct SmallTextButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.Fonts.caption)
            .foregroundStyle(Theme.Colors.ink)
            .padding(.horizontal, Theme.Space.m)
            .frame(height: Theme.Size.smallButton)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(.rect)
            .focusOutline()
    }
}

extension View {
    /// Asks before a file's items are added.
    func asksBeforeAdding(_ list: ListImport, waits: Bool = false) -> some View { modifier(AddQuestion(list: list, waits: waits)) }
}

private struct AddQuestion: ViewModifier {
    let list: ListImport
    let waits: Bool
    @Environment(\.modelContext) private var context

    func body(content: Content) -> some View {
        content.confirmationDialog("Add \(count(list.found?.new.count ?? 0, "item")) to your collection?",
                                   isPresented: Binding { list.found != nil && !waits } set: { if !$0 { list.found = nil } }, presenting: list.found) { found in
            Button("Add") { list.add(found, to: context) }
        } message: { found in
            if found.here > 0 { Text("\(count(found.here, "item")) you already have won’t change.") }
        }
    }
}
