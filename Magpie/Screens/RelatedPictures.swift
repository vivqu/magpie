import AppKit
import MagpieCore
import SwiftUI

/// Where the main picture and the related ones sit, loosely around it. The numbers run the way the list does.
struct RelatedLayout: Equatable {
    static let most = 8
    let main: CGRect
    let pictures: [CGRect]

    /// The middle of each place, as a share of the space.
    private static let places: [CGPoint] = [
        CGPoint(x: 0.127, y: 0.232), CGPoint(x: 0.412, y: 0.127), CGPoint(x: 0.640, y: 0.145), CGPoint(x: 0.814, y: 0.190),
        CGPoint(x: 0.845, y: 0.532), CGPoint(x: 0.834, y: 0.849), CGPoint(x: 0.124, y: 0.560), CGPoint(x: 0.134, y: 0.858),
    ]
    /// Which places are used, so a few pictures don't all end up along one side.
    private static let used: [[Int]] = [
        [], [3], [0, 5], [0, 3, 5], [0, 3, 5, 6], [0, 1, 3, 5, 6], [0, 1, 3, 4, 5, 6], [0, 1, 2, 3, 4, 5, 6], [0, 1, 2, 3, 4, 5, 6, 7],
    ]

    /// With no pictures, the main one has all the room.
    init(count: Int, in size: CGSize) {
        guard count > 0 else {
            let edge = Theme.Space.section
            main = CGRect(x: edge, y: edge, width: max(size.width - edge * 2, 1), height: max(size.height - edge, 1))
            pictures = []
            return
        }
        func frame(_ middle: CGPoint, _ width: CGFloat, _ height: CGFloat) -> CGRect {
            CGRect(x: (middle.x - width / 2) * size.width, y: (middle.y - height / 2) * size.height, width: width * size.width, height: height * size.height)
        }
        main = frame(CGPoint(x: 0.527, y: 0.594), 0.39, 0.554)
        pictures = Self.used[min(count, Self.most)].map { frame(Self.places[$0], 0.155, 0.238) }
    }
}

/// The related items' pictures. Each opens its item.
struct RelatedPictures: View {
    let items: [Item]
    let layout: RelatedLayout
    let open: (Item) -> Void

    var body: some View {
        ForEach(Array(zip(items, layout.pictures).enumerated()), id: \.element.0.persistentModelID) { index, pair in
            let (item, frame) = pair
            Button { open(item) } label: {
                Group {
                    if let file = item.orderedImages.first?.shownFile { StoredImage(file: file) } else { MissingImage() }
                }
                .frame(width: frame.width, height: frame.height)
                .contentShape(.rect)
            }
            .quiet()
            .help(item.name)
            .accessibilityLabel("\(item.name), \(item.isOwned ? "in my collection" : "saved")")
            .overlay(alignment: .bottomLeading) {
                HStack(spacing: Theme.Space.xs) {
                    OwnedDot(isOwned: item.isOwned)
                    Text("\(index + 1)").font(Theme.Fonts.caption).foregroundStyle(Theme.Colors.ink)
                }
                .fixedSize()
                .offset(x: -Theme.Space.l, y: Theme.Space.s)
                .accessibilityHidden(true)
            }
            .position(x: frame.midX, y: frame.midY)
        }
    }
}

/// Filled for something owned, open for something only saved.
private struct OwnedDot: View {
    let isOwned: Bool

    var body: some View {
        Circle().fill(isOwned ? Theme.Colors.ink : .clear)
            .strokeBorder(Theme.Colors.ink, lineWidth: Theme.Size.line)
            .frame(width: Theme.Size.dot, height: Theme.Size.dot)
            .accessibilityHidden(true)
    }
}

/// The numbered list under an item's details, with the eye that shows and hides the pictures.
struct RelatedList: View {
    /// What's owned comes first.
    let items: [Item]
    @Binding var showsPictures: Bool
    let open: (Item) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            RowLine().padding(.bottom, Theme.Space.s)
            Button { showsPictures.toggle() } label: {
                HStack(spacing: Theme.Space.m) {
                    Text("Related items").font(Theme.Fonts.control).foregroundStyle(Theme.Colors.inkSoft)
                    Image(systemName: showsPictures ? "eye" : "eye.slash").font(Theme.Fonts.control)
                }
                .frame(height: Theme.Size.relatedRow)
                .contentShape(.rect)
            }
            .quiet()
            .help(showsPictures ? "Hide their pictures" : "Show their pictures")
            .accessibilityLabel("Pictures of related items")
            .accessibilityValue(showsPictures ? "Shown" : "Hidden")
            ForEach(Array(items.enumerated()), id: \.element.persistentModelID) { index, item in
                if index == 0 || items[index - 1].isOwned != item.isOwned { heading(isOwned: item.isOwned).padding(.top, index == 0 ? 0 : Theme.Space.s) }
                Button { open(item) } label: { RelatedRow(number: index + 1, item: item) }
                    .quiet()
            }
        }
        .padding(.bottom, Theme.Space.m)
    }

    private func heading(isOwned: Bool) -> some View {
        HStack(spacing: Theme.Space.s) {
            OwnedDot(isOwned: isOwned)
            Text(isOwned ? "In my collection" : "Saved").font(Theme.Fonts.control).foregroundStyle(Theme.Colors.inkSoft)
        }
        .frame(height: Theme.Size.relatedRow)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct RelatedRow: View {
    let number: Int
    let item: Item
    @State private var isHovering = false

    /// When it was bought, or what it costs. Empty when that isn't known.
    private var note: String {
        item.isOwned ? item.dateBought.map { "Bought \(BoughtDay.year($0))" } ?? "" : item.price.map { Prices.main($0.details) } ?? ""
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text("\(number)").font(Theme.Fonts.control).monospacedDigit().frame(width: Theme.Space.xxl, alignment: .leading)
                .accessibilityHidden(true)
            Text(item.name).font(Theme.Fonts.body).underline(isHovering)
            Spacer(minLength: Theme.Space.m)
            Text(note).font(Theme.Fonts.control).foregroundStyle(Theme.Colors.inkSoft).fixedSize()
        }
        .lineLimit(1)
        .frame(height: Theme.Size.relatedRow)
        .contentShape(.rect)
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .combine)
    }
}

/// On something saved, the owned things of the same type with their size and how they fit, to compare with.
struct OwnedLikeThis: View {
    let items: [Item]
    let open: (Item) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            ForEach(items, id: \.persistentModelID) { item in
                Button { open(item) } label: {
                    HStack(alignment: .top, spacing: Theme.Space.m) {
                        Group {
                            if let file = item.orderedImages.first?.shownFile { StoredImage(file: file) } else { MissingImage() }
                        }
                        .frame(width: Theme.Size.sizedImage, height: Theme.Size.sizedImage)
                        VStack(alignment: .leading, spacing: Theme.Space.xs) {
                            Text(item.size.isEmpty ? item.name : "\(item.name), size \(item.size)").font(Theme.Fonts.body)
                            if !item.fit.isEmpty {
                                Text(item.fit).font(Theme.Fonts.control).foregroundStyle(Theme.Colors.inkSoft)
                            }
                        }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(.rect)
                }
                .quiet()
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.top, Theme.Space.xs)
    }
}

/// The Related items row in both forms: a field that finds items, its matches in a box that never changes size, and the
/// linked items under that, so linking one doesn't move the field. Choosing a match turns its link on or off.
struct RelatedField: View {
    let draft: ItemDraft
    let items: [Item]
    /// Told when the field gets the keyboard, so the form can bring the matches into view.
    let started: () -> Void
    @State private var text = ""
    /// Nil until something is typed or pointed at, so Return in an empty field does nothing.
    @State private var highlighted: Int?
    @State private var place = ScrollPosition()
    @State private var offset: CGFloat = 0
    /// Where the pointer was when an arrow key was pressed. Rows sliding under a still pointer don't take the highlight.
    @State private var pointer: CGPoint?
    @FocusState private var isFocused: Bool

    private var isBlank: Bool { text.allSatisfy(\.isWhitespace) }

    var body: some View {
        let matches = isBlank ? [] : ItemSearch.matches(text, in: items, leavingOut: [draft.item])
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            TextField("Related items", text: $text, prompt: Text("Search your items").foregroundStyle(Theme.Colors.inkSoft))
                .textFieldStyle(.plain)
                .labelsHidden()
                .focused($isFocused)
                .onSubmit { if let highlighted, matches.indices.contains(highlighted) { toggle(matches[highlighted]) } }
                .onKeyPress(.downArrow) { move(1, in: matches) }
                .onKeyPress(.upArrow) { move(-1, in: matches) }
                .onKeyPress(.escape) {
                    guard !text.isEmpty else { return .ignored }
                    text = ""
                    return .handled
                }
                .onChange(of: text) {
                    highlighted = isBlank ? nil : 0
                    place.scrollTo(edge: .top)
                }
                .onChange(of: isFocused) { if isFocused { started() } }
            box(matches)
            ForEach(draft.fields.related, id: \.persistentModelID) { item in chosen(item) }
        }
    }

    private func box(_ matches: [Item]) -> some View {
        Group {
            if matches.isEmpty {
                Text(isBlank ? "Search by name, brand or type" : "Nothing matches")
                    .font(Theme.Fonts.control).foregroundStyle(Theme.Colors.inkSoft)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(matches.enumerated()), id: \.element.persistentModelID) { index, item in
                            Button { toggle(item) } label: { match(item, isHighlighted: index == highlighted) }
                                .quiet(outlineInside: true)
                                .onHover { if $0, NSEvent.mouseLocation != pointer { highlighted = index } }
                        }
                    }
                }
                .scrollPosition($place)
                // A list that fits leaves scrolling to the form.
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.never)
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { offset = $1 }
                .overlay(alignment: .topTrailing) { bar(count: matches.count) }
            }
        }
        .frame(height: MatchList.height)
        .padding(Theme.Size.line)
        .border(matches.isEmpty ? Theme.Colors.line : Theme.Colors.ink, width: Theme.Size.line)
    }

    /// macOS hides its own scroll bar until something moves. This one stays while there's more than fits.
    @ViewBuilder private func bar(count: Int) -> some View {
        if let bar = MatchList.bar(count: count, offset: offset) {
            Capsule().fill(Theme.Colors.inkSoft)
                .frame(width: Theme.Size.matchBar, height: bar.length)
                .offset(x: -Theme.Size.outline, y: bar.start)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private func move(_ step: Int, in matches: [Item]) -> KeyPress.Result {
        guard !matches.isEmpty else { return .ignored }
        pointer = NSEvent.mouseLocation
        let next = min(max((highlighted ?? -1) + step, 0), matches.count - 1)
        highlighted = next
        if let offset = MatchList.offset(showing: next, from: offset) { place.scrollTo(y: offset) }
        return .handled
    }

    /// The search stays, so several can be linked in a row.
    private func toggle(_ item: Item) {
        draft.toggleRelated(item)
        isFocused = true
    }

    private func chosen(_ item: Item) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
            Text(item.name)
            Spacer(minLength: 0)
            Text(item.brand).font(Theme.Fonts.control).foregroundStyle(Theme.Colors.inkSoft)
            Button { draft.fields.related.removeAll { $0.isSame(as: item) } } label: {
                Image(systemName: "xmark").font(Theme.Fonts.removeIcon)
                    .frame(width: Theme.Size.removeArea, height: Theme.Size.removeArea)
                    .contentShape(.rect)
            }
            .quiet()
            .help("Remove the link")
            .accessibilityLabel("Remove \(item.name)")
            // The click area is taller than the text, and the row shouldn't grow for it.
            .padding(.vertical, -Theme.Space.xs)
        }
        .lineLimit(1)
    }

    private func match(_ item: Item, isHighlighted: Bool) -> some View {
        let isLinked = draft.fields.related.contains { $0.isSame(as: item) }
        return HStack(spacing: Theme.Space.m) {
            Group {
                if let file = item.orderedImages.first?.shownFile { StoredImage(file: file) } else { MissingImage() }
            }
            .frame(width: Theme.Size.matchImage, height: Theme.Size.matchImage)
            Text(item.name)
            Spacer(minLength: 0)
            Text(item.brand).font(Theme.Fonts.control).foregroundStyle(Theme.Colors.inkSoft)
            // Its space is always there, so nothing shifts.
            Image(systemName: "checkmark").font(Theme.Fonts.chevronIcon).opacity(isLinked ? 1 : 0)
        }
        .lineLimit(1)
        .padding(.leading, Theme.Space.s)
        .padding(.trailing, Theme.Space.m)
        .frame(height: Theme.Size.formRow)
        .background(isHighlighted ? Theme.Colors.imageArea : Theme.Colors.paper)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([item.name, item.brand].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityValue(isLinked ? "Linked" : "Not linked")
    }
}

/// The sizes of the box of matches, which shows four at a time.
enum MatchList {
    static let row = Theme.Size.formRow
    static let height = row * 4

    /// How far to scroll so a match is whole in the box. Nil when it already is.
    static func offset(showing index: Int, from offset: CGFloat) -> CGFloat? {
        let top = CGFloat(index) * row
        if top < offset { return top }
        return top + row > offset + height ? top + row - height : nil
    }

    /// Where the scroll bar sits, or nil when everything fits.
    static func bar(count: Int, offset: CGFloat) -> (start: CGFloat, length: CGFloat)? {
        bar(content: CGFloat(count) * row, height: height, offset: offset)
    }

    static func bar(content: CGFloat, height: CGFloat, offset: CGFloat) -> (start: CGFloat, length: CGFloat)? {
        guard content > height else { return nil }
        let edge = Theme.Size.outline, track = height - 2 * edge
        let length = max(track * height / content, row / 2)
        return (edge + (track - length) * min(max(offset / (content - height), 0), 1), length)
    }
}
