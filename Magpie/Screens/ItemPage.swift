import MagpieCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct ItemPage: View {
    let item: Item
    let goBack: () -> Void
    /// For something owned, sometimes with a field for the cursor to start in.
    let edit: (OwnedField?) -> Void
    /// Nil for something that's owned already.
    var buy: (() -> Void)?
    let open: (Item) -> Void
    @Query(filter: #Predicate<Item> { $0.isOwned }, sort: \Item.position) private var owned: [Item]
    @State private var shownFile: String?
    @State private var isChoosingFile = false
    @State private var isDropTarget = false
    /// Why a photo couldn't be added.
    @State private var photoMessage = ""
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("ShowsRelatedPictures") private var showsRelated = false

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
            .quiet()
            .keyboardShortcut("[")
            .accessibilityLabel("Back")
            .padding(.leading, Theme.Space.m)
            .padding(.top, Theme.Space.m)
        }
    }

    private var pictures: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xl) {
            GeometryReader { proxy in
                let related = showsRelated ? Array(item.relatedOwnedFirst.prefix(RelatedLayout.most)) : []
                let layout = RelatedLayout(count: related.count, in: proxy.size)
                ZStack(alignment: .topLeading) {
                    mainPicture
                        .frame(width: layout.main.width, height: layout.main.height)
                        .position(x: layout.main.midX, y: layout.main.midY)
                    RelatedPictures(items: related, layout: layout, open: open)
                }
                .animation(Movement.related(reduceMotion: reduceMotion), value: showsRelated)
            }
            // One photo is already showing, so a row of one would add nothing. Something owned always has the box for more.
            if photos.count > 1 || item.isOwned {
                ScrollViewReader { row in
                    ScrollView(.horizontal) { photoRow.padding(2 * Theme.Size.outline) }
                        .scrollIndicators(.hidden)
                        .scrollBounceBehavior(.basedOnSize)
                        .fixedSize(horizontal: false, vertical: true)
                        // Room for the outline, which sits outside the photo.
                        .padding(-2 * Theme.Size.outline)
                        .onChange(of: shown) { if let shown { row.scrollTo(shown) } }
                }
                .padding(.horizontal, Theme.Space.section)
                if !photoMessage.isEmpty {
                    Text(photoMessage).font(Theme.Fonts.control).padding(.horizontal, Theme.Space.section)
                }
            }
        }
        .onDrop(of: item.isOwned ? [.fileURL, .image] : [], isTargeted: $isDropTarget) { providers in
            guard !providers.isEmpty else { return false }
            Task { await add(await DroppedImage.data(from: providers)) }
            return true
        }
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            guard let urls = try? result.get() else { return }
            Task { await add(urls.map { (try? Data(contentsOf: $0)) ?? Data() }) }
        }
        .photoKeys { isRight in
            guard let next = PhotoKeys.next(after: shown, in: photos.map(\.originalFile), forward: isRight) else { return false }
            shownFile = next
            return true
        }
    }

    /// Saves the photos at once. Edit can take them out again.
    private func add(_ images: [Data]) async {
        let draft = ItemDraft(item)
        guard let added = await draft.addOwn(images) else {
            photoMessage = draft.message
            return draft.discard()
        }
        let unread = draft.message
        guard draft.save() else {
            photoMessage = draft.message
            return draft.discard()
        }
        photoMessage = unread
        // Saving can turn it into another kind of file.
        let place = draft.fields.photos.firstIndex { $0.file == added } ?? draft.fields.photos.lastIndex(where: \.isOwn)
        shownFile = place.map { draft.fields.photos[$0].file }
    }

    private var addTile: some View {
        Button { isChoosingFile = true } label: {
            Text("Add").font(Theme.Fonts.caption)
                .frame(width: Theme.Size.photoTile.width, height: Theme.Size.photoTile.height)
                .overlay { Rectangle().strokeBorder(isDropTarget ? Theme.Colors.ink : Theme.Colors.edge, style: Theme.Size.dashed) }
                .contentShape(.rect)
        }
        .quiet()
        .help("Choose an image, or drop one anywhere on this side")
        .accessibilityLabel("Add a photo")
    }

    private var mainPicture: some View {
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
        .accessibilityElement()
        .accessibilityLabel(shown == nil ? "No image yet" : "Photo of \(item.name)")
    }

    private var photoRow: some View {
        HStack(spacing: Theme.Space.m) {
            ForEach(Array(photos.enumerated()), id: \.element.originalFile) { index, photo in
                Button { shownFile = photo.originalFile } label: {
                    PhotoTile(file: photo.shownFile, isSelected: photo.originalFile == shown)
                }
                .quiet()
                .photoMenu(photo.shownFile, name: item.name)
                .accessibilityLabel("Photo \(index + 1)")
                .accessibilityAddTraits(photo.originalFile == shown ? .isSelected : [])
            }
            if item.isOwned { addTile }
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Space.s) {
                if !item.brand.isEmpty { Text(item.brand).font(Theme.Fonts.body) }
                if item.buyIn.tag != nil, !item.isOwned { TagLabel(place: item.buyIn) }
            }
            Text(item.name)
                .font(Theme.Fonts.title)
                .padding(.top, Theme.Space.s)
                .accessibilityAddTraits(.isHeader)
            if let price = item.price?.details, !item.isOwned {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                    Text(Prices.main(price)).font(Theme.Fonts.price)
                    if let note = Prices.conversionNote(price) {
                        Text(note).font(Theme.Fonts.control).foregroundStyle(Theme.Colors.inkSoft)
                    }
                }
                .padding(.top, Theme.Space.m)
            }
            Spacer().frame(height: Theme.Space.xl)
            if item.isOwned { OwnedDetails(item: item) { edit($0) } } else { savedDetails }
            let related = item.relatedOwnedFirst
            if !related.isEmpty { RelatedList(items: related, showsPictures: $showsRelated, open: open).textSelection(.disabled) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    private var savedDetails: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !item.category.isEmpty || !item.type.isEmpty {
                section("Type") { Text([item.category, item.type].filter { !$0.isEmpty }.joined(separator: " › ")) }
            }
            let sized = item.sizedLikeThis(in: CollectionScreen.newestFirst(owned))
            if !sized.isEmpty { section("\(item.type) I own") { OwnedLikeThis(items: sized, open: open) }.textSelection(.disabled) }
            if !item.recommendedBy.isEmpty || item.recommendedByURL != nil {
                section("Recommended by") {
                    if !item.recommendedBy.isEmpty { Text(item.recommendedBy) }
                    if let link = item.recommendedByURL.flatMap({ URL(string: $0) }) {
                        Button { openURL(link) } label: { Text(link.host() ?? "Link").underline() }
                            .quiet()
                    }
                }
            }
            if !item.details.isEmpty { section("Description") { Text(item.details) } }
            if !item.notes.isEmpty { section("Notes") { Text(item.notes) } }
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            RowLine().padding(.bottom, Theme.Space.s)
            Text(title).font(Theme.Fonts.control).foregroundStyle(Theme.Colors.inkSoft)
            content().font(Theme.Fonts.body).lineSpacing(Theme.Size.bodyLeading)
        }
        .padding(.bottom, Theme.Space.m)
    }

    private var buttons: some View {
        HStack(spacing: Theme.Space.s) {
            Spacer()
            Button("Edit") { edit(nil) }.buttonStyle(TextButtonStyle()).keyboardShortcut("e")
            if let buy { Button("I bought it", action: buy).buttonStyle(OutlineButtonStyle()) }
            if let url = item.url.flatMap({ URL(string: $0) }) {
                if item.isOwned {
                    Button("Open product page") { openURL(url) }.buttonStyle(OutlineButtonStyle())
                } else {
                    Button("Open in shop") { openURL(url) }.buttonStyle(SolidButtonStyle())
                }
            }
        }
        .padding(.top, Theme.Space.l)
    }
}

/// A small photo in a row. The one showing has an outline, set a little way off.
struct PhotoTile: View {
    let file: String
    let isSelected: Bool
    var back = Theme.Colors.tile

    var body: some View {
        StoredImage(file: file)
            .frame(width: Theme.Size.photoTile.width, height: Theme.Size.photoTile.height)
            .background(back)
            .overlay {
                if isSelected {
                    Rectangle().strokeBorder(Theme.Colors.ink, lineWidth: Theme.Size.outline)
                        .padding(-2 * Theme.Size.outline)
                }
            }
            .contentShape(.rect)
    }
}
