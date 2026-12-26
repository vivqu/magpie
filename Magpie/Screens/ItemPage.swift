import MagpieCore
import SwiftUI

struct ItemPage: View {
    let item: Item
    let goBack: () -> Void
    let edit: () -> Void
    @State private var shownFile: String?
    @Environment(\.openURL) private var openURL

    private var photos: [ItemImage] { item.orderedImages }
    private var shown: String? { photos.first { $0.originalFile == shownFile }?.originalFile ?? photos.first?.originalFile }

    var body: some View {
        HStack(spacing: 0) {
            pictures
            VStack(alignment: .leading, spacing: 0) {
                ScrollView { details.padding(.top, Theme.Space.section) }
                    .scrollBounceBehavior(.basedOnSize)
                buttons
            }
            .frame(width: Theme.Size.detailsColumn)
            .padding(.trailing, Theme.Space.section)
        }
        .padding(.bottom, Theme.Space.xxl)
        .foregroundStyle(Theme.Colors.ink)
        .overlay(alignment: .topLeading) {
            Button(action: goBack) {
                Image(systemName: "chevron.left").font(Theme.Fonts.backIcon)
                    .frame(width: Theme.Size.button, height: Theme.Size.button)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .keyboardShortcut("[")
            .accessibilityLabel("Back")
            .padding(.leading, 11)
            .padding(.top, 11)
        }
    }

    private var pictures: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xl) {
            Group {
                if let shown = photos.first(where: { $0.originalFile == shown })?.shownFile {
                    StoredImage(file: shown, size: .full).id(shown)
                        .contentShape(.rect)
                        .photoMenu(shown, name: item.name)
                } else {
                    MissingImage()
                        .frame(maxWidth: Theme.Size.missingImage.width, maxHeight: Theme.Size.missingImage.height)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.top, Theme.Space.section)
            .accessibilityElement()
            .accessibilityLabel(shown == nil ? "No image yet" : "Photo of \(item.name)")
            // One photo is already showing, so a row of one would add nothing.
            if photos.count > 1 {
                ScrollViewReader { row in
                    ScrollView(.horizontal) { photoRow.padding(2 * Theme.Size.outline) }
                        .scrollIndicators(.hidden)
                        .scrollBounceBehavior(.basedOnSize)
                        .fixedSize(horizontal: false, vertical: true)
                        // Room for the outline, which sits outside the photo.
                        .padding(-2 * Theme.Size.outline)
                        .onChange(of: shown) { if let shown { row.scrollTo(shown) } }
                }
            }
        }
        .padding(.horizontal, Theme.Space.section)
        .photoKeys { isRight in
            guard let next = PhotoKeys.next(after: shown, in: photos.map(\.originalFile), forward: isRight) else { return false }
            shownFile = next
            return true
        }
    }

    private var photoRow: some View {
        HStack(spacing: Theme.Space.m) {
            ForEach(Array(photos.enumerated()), id: \.element.originalFile) { index, photo in
                Button { shownFile = photo.originalFile } label: {
                    PhotoTile(file: photo.shownFile, isSelected: photo.originalFile == shown)
                }
                .buttonStyle(.plain)
                .photoMenu(photo.shownFile, name: item.name)
                .accessibilityLabel("Photo \(index + 1)")
                .accessibilityAddTraits(photo.originalFile == shown ? .isSelected : [])
            }
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Space.s) {
                if !item.brand.isEmpty { Text(item.brand).font(Theme.Fonts.body) }
                if let tag = item.buyIn.tag { TagLabel(text: tag) }
            }
            Text(item.name)
                .font(Theme.Fonts.title)
                .padding(.top, Theme.Space.s)
                .accessibilityAddTraits(.isHeader)
            if let price = item.price?.details {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                    Text(Prices.main(price)).font(Theme.Fonts.itemPrice)
                    if let note = Prices.conversionNote(price) {
                        Text(note).font(Theme.Fonts.control).foregroundStyle(Theme.Colors.inkSoft)
                    }
                }
                .padding(.top, Theme.Space.m)
            }
            Spacer().frame(height: Theme.Space.xl)
            if !item.category.isEmpty || !item.type.isEmpty {
                section("Type") { Text([item.category, item.type].filter { !$0.isEmpty }.joined(separator: " › ")) }
            }
            if !item.recommendedBy.isEmpty || item.recommendedByURL != nil {
                section("Recommended by") {
                    if !item.recommendedBy.isEmpty { Text(item.recommendedBy) }
                    if let link = item.recommendedByURL.flatMap({ URL(string: $0) }) {
                        Button { openURL(link) } label: { Text(link.host() ?? "Link").underline() }
                            .buttonStyle(.plain)
                    }
                }
            }
            if !item.details.isEmpty { section("Description") { Text(item.details) } }
            if !item.notes.isEmpty { section("Notes") { Text(item.notes) } }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            RowLine().padding(.bottom, Theme.Space.s)
            Text(title).font(Theme.Fonts.control).foregroundStyle(Theme.Colors.inkSoft)
            content().font(Theme.Fonts.body)
        }
        .padding(.bottom, Theme.Space.m)
    }

    private var buttons: some View {
        HStack(spacing: Theme.Space.s) {
            Spacer()
            Button("Edit", action: edit).buttonStyle(TextButtonStyle()).keyboardShortcut("e")
            if let url = item.url.flatMap({ URL(string: $0) }) {
                Button("Open in shop") { openURL(url) }.buttonStyle(SolidButtonStyle())
            }
        }
        .padding(.top, Theme.Space.l)
    }
}

/// A small photo in a row. The one showing has an outline, set a little way off.
struct PhotoTile: View {
    let file: String
    let isSelected: Bool

    var body: some View {
        StoredImage(file: file)
            .frame(width: Theme.Size.photoTile.width, height: Theme.Size.photoTile.height)
            .background(Theme.Colors.tile)
            .overlay {
                if isSelected {
                    Rectangle().strokeBorder(Theme.Colors.ink, lineWidth: Theme.Size.outline)
                        .padding(-2 * Theme.Size.outline)
                }
            }
            .contentShape(.rect)
    }
}
