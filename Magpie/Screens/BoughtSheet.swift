import SwiftUI
import UniformTypeIdentifiers

/// "I bought it", on a saved item. Everything in it is optional, and nothing changes until the item moves to Collection.
struct BoughtSheet: View {
    @Bindable var draft: ItemDraft
    /// Called once it's saved as owned.
    let finish: () -> Void
    let cancel: () -> Void
    @State private var isChoosingFile = false
    @State private var isDropTarget = false
    @State private var isPickingDate = false
    /// The photos it had when this opened.
    @State private var before: [String] = []
    @FocusState private var isPriceFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Space.xl) {
                picture
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Text("I bought it").font(Theme.Fonts.title).accessibilityAddTraits(.isHeader)
                    Text(draft.fields.name).font(Theme.Fonts.body).foregroundStyle(Theme.Colors.inkSoft).lineLimit(2)
                }
            }
            .padding(.bottom, Theme.Space.xl)
            row("Paid") { PriceField(draft: draft, isFocused: $isPriceFocused, hint: draft.hasSavedPrice ? "the saved price, click to change" : nil) }
            row("Bought") { BoughtDateField(date: $draft.fields.dateBought, prompt: "Optional", isOpen: $isPickingDate) }
            row("Size") {
                TextField("Size", text: $draft.fields.size, prompt: Text("Optional").foregroundStyle(Theme.Colors.inkSoft))
                    .textFieldStyle(.plain).labelsHidden()
            }
            row("Photo") { photoChoice }
            if !draft.message.isEmpty {
                Text(draft.message).font(Theme.Fonts.body).fixedSize(horizontal: false, vertical: true).padding(.top, Theme.Space.m)
            }
            HStack(spacing: Theme.Space.s) {
                Spacer()
                Button("Cancel", action: cancel).buttonStyle(TextButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Move to Collection") { if draft.move(toCollection: true) { finish() } }.buttonStyle(SolidButtonStyle())
            }
            .padding(.top, Theme.Space.xl)
        }
        .foregroundStyle(Theme.Colors.ink)
        .tint(Theme.Colors.ink)
        .padding(Theme.Space.xxl)
        .frame(width: Theme.Size.boughtSheet)
        .background(Theme.Colors.paper)
        .contentShape(.rect)
        // Clicking anywhere else keeps the price.
        .onTapGesture { isPriceFocused = false }
        .onAppear { before = draft.fields.photos.map(\.file) }
        .onDrop(of: [.fileURL, .image], isTargeted: $isDropTarget) { providers in
            guard !providers.isEmpty else { return false }
            Task { await draft.addFirst(await DroppedImage.data(from: providers)) }
            return true
        }
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            guard let urls = try? result.get() else { return }
            Task { await draft.addFirst(urls.map { (try? Data(contentsOf: $0)) ?? Data() }) }
        }
    }

    private var picture: some View {
        Group {
            if let photo = draft.fields.photos.first {
                StoredImage(file: photo.shown).id(photo.shown).padding(Theme.Space.s)
            } else {
                MissingImage()
            }
        }
        .frame(width: Theme.Size.boughtPhoto.width, height: Theme.Size.boughtPhoto.height)
        .background(Theme.Colors.tile)
        .overlay { if isDropTarget { Rectangle().strokeBorder(Theme.Colors.ink, style: Theme.Size.dashed) } }
        .accessibilityHidden(true)
    }

    @ViewBuilder private var photoChoice: some View {
        let own = draft.fields.photos.filter { !before.contains($0.file) }
        if !own.isEmpty {
            HStack(spacing: 0) {
                Text("Yours goes first. ")
                link("Take it out") { own.forEach { draft.remove($0) } }
            }
        } else if draft.fields.photos.isEmpty {
            link("Use my own") { isChoosingFile = true }
        } else {
            HStack(spacing: 0) {
                Text(draft.fields.photos.contains { !$0.isOwn } ? "Keep the shop’s, or " : "Keep this one, or ")
                link("use my own") { isChoosingFile = true }
            }
        }
    }

    private func link(_ text: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(text).underline() }.quiet()
    }

    private func row(_ label: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 0) {
            RowLine()
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(label).font(Theme.Fonts.control).foregroundStyle(Theme.Colors.inkSoft)
                    .frame(width: Theme.Size.boughtLabel, alignment: .leading)
                    .accessibilityHidden(true)
                content().font(Theme.Fonts.body).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, Theme.Space.m)
            .frame(minHeight: Theme.Size.formRow - Theme.Size.line)
        }
    }
}
