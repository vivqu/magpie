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
            .buttonStyle(.plain)
            .help(item.name)
            .accessibilityLabel(item.name)
            .overlay(alignment: .bottomLeading) {
                Text("\(index + 1)").font(Theme.Fonts.caption).foregroundStyle(Theme.Colors.ink)
                    .fixedSize()
                    .offset(x: -Theme.Space.l, y: Theme.Space.s)
                    .accessibilityHidden(true)
            }
            .position(x: frame.midX, y: frame.midY)
        }
    }
}

/// The numbered list under an item's details, with the eye that shows and hides the pictures.
struct RelatedList: View {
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
            .buttonStyle(.plain)
            .help(showsPictures ? "Hide their pictures" : "Show their pictures")
            .accessibilityLabel("Pictures of related items")
            .accessibilityValue(showsPictures ? "Shown" : "Hidden")
            ForEach(Array(items.enumerated()), id: \.element.persistentModelID) { index, item in
                Button { open(item) } label: { RelatedRow(number: index + 1, item: item) }
                    .buttonStyle(.plain)
            }
        }
        .padding(.bottom, Theme.Space.m)
    }
}

private struct RelatedRow: View {
    let number: Int
    let item: Item
    @State private var isHovering = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text("\(number)").font(Theme.Fonts.control).monospacedDigit().frame(width: Theme.Space.xxl, alignment: .leading)
                .accessibilityHidden(true)
            Text(item.name).font(Theme.Fonts.body).underline(isHovering)
            Spacer(minLength: Theme.Space.m)
            Text(item.brand).font(Theme.Fonts.control).foregroundStyle(Theme.Colors.inkSoft)
        }
        .lineLimit(1)
        .frame(height: Theme.Size.relatedRow)
        .contentShape(.rect)
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .combine)
    }
}

/// The Related items row in the form: the linked items, and a field that finds more.
struct RelatedField: View {
    let draft: ItemDraft
    let items: [Item]
    /// Told when the list of matches opens or closes, so the form can bring it into view.
    let changed: () -> Void
    @State private var text = ""
    @State private var highlighted = 0
    @FocusState private var isFocused: Bool

    private var matches: [Item] {
        isFocused ? ItemSearch.matches(text, in: items, leavingOut: draft.fields.related + [draft.item]) : []
    }

    var body: some View {
        let matches = matches
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            ForEach(draft.fields.related, id: \.persistentModelID) { item in chosen(item) }
            TextField("Related items", text: $text, prompt: Text("Search your items"))
                .textFieldStyle(.plain)
                .labelsHidden()
                .focused($isFocused)
                .onSubmit { if matches.indices.contains(highlighted) { add(matches[highlighted]) } }
                .onKeyPress(.downArrow) { move(1, in: matches) }
                .onKeyPress(.upArrow) { move(-1, in: matches) }
                .onKeyPress(.escape) {
                    guard !text.isEmpty else { return .ignored }
                    text = ""
                    return .handled
                }
                .onChange(of: text) {
                    highlighted = 0
                    changed()
                }
            if !matches.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(matches.enumerated()), id: \.element.persistentModelID) { index, item in
                        Button { add(item) } label: { match(item, isHighlighted: index == highlighted) }
                            .buttonStyle(.plain)
                            .onHover { if $0 { highlighted = index } }
                    }
                }
                .border(Theme.Colors.ink, width: Theme.Size.line)
            }
        }
    }

    private func move(_ step: Int, in matches: [Item]) -> KeyPress.Result {
        guard !matches.isEmpty else { return .ignored }
        highlighted = min(max(highlighted + step, 0), matches.count - 1)
        return .handled
    }

    private func add(_ item: Item) {
        draft.fields.related.append(item)
        text = ""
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
            .buttonStyle(.plain)
            .help("Remove the link")
            .accessibilityLabel("Remove \(item.name)")
            // The click area is taller than the text, and the row shouldn't grow for it.
            .padding(.vertical, -Theme.Space.xs)
        }
        .lineLimit(1)
    }

    private func match(_ item: Item, isHighlighted: Bool) -> some View {
        HStack(spacing: Theme.Space.m) {
            Group {
                if let file = item.orderedImages.first?.shownFile { StoredImage(file: file) } else { MissingImage() }
            }
            .frame(width: Theme.Size.matchImage, height: Theme.Size.matchImage)
            Text(item.name)
            Spacer(minLength: 0)
            Text(item.brand).font(Theme.Fonts.control).foregroundStyle(Theme.Colors.inkSoft)
        }
        .lineLimit(1)
        .padding(.leading, Theme.Space.xs + 2)
        .padding(.trailing, Theme.Space.m)
        .frame(height: Theme.Size.formRow)
        .background(isHighlighted ? Theme.Colors.imageArea : Theme.Colors.paper)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
