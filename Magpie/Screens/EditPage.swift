import AppKit
import MagpieCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// The form for an item, the same for a new one as for one being edited. Only a new one can still be waiting for its page.
struct EditPage: View {
    @Bindable var draft: ItemDraft
    /// For an owned item, the field its page was asked about.
    var startsAt: OwnedField?
    let finish: () -> Void
    let delete: () -> Void
    /// Opens an item that was already saved.
    let open: (Item) -> Void
    @State private var isConfirmingDelete = false
    @Query(sort: \Item.position) private var items: [Item]
    /// The photo being looked at, which needn't be the main one.
    @State private var previewed: String?
    @Environment(\.undoManager) private var undo
    @State private var isNamingType = false
    @State private var categories = Categories.standard
    @State private var isChoosingFile = false
    @State private var isDropTarget = false
    @FocusState private var isPriceFocused: Bool
    @FocusState private var focused: OwnedField?
    @State private var isPickingDate = false

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                pictures.frame(width: proxy.size.width / 2)
                VStack(spacing: 0) {
                    ScrollViewReader { scroll in
                        ScrollView {
                            form { scroll.scrollTo("related") }
                                .padding(.top, Theme.Space.xxl + Theme.Space.xs)
                        }
                        .task {
                            guard let startsAt else { return }
                            // A moment later, or the form gives the cursor to its first field instead.
                            try? await Task.sleep(for: .milliseconds(50))
                            scroll.scrollTo(startsAt, anchor: .center)
                            switch startsAt {
                            case .paid: draft.startEditingPrice()
                            case .bought: isPickingDate = true
                            default: focused = startsAt
                            }
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        // It would cover the × that unlinks a related item. Hidden isn't enough with a mouse.
                        .scrollIndicators(.never)
                    }
                    buttons
                }
                .padding(.horizontal, Theme.Space.section)
                .padding(.bottom, Theme.Space.xxl - Theme.Space.xs)
                .contentShape(.rect)
                // Clicking anywhere else keeps the price.
                .onTapGesture { isPriceFocused = false }
            }
        }
        .foregroundStyle(Theme.Colors.ink)
        .onAppear { categories = draft.categoryFile.read().categories }
        .photoKeys { isRight in
            guard let next = PhotoKeys.next(after: shown, in: draft.fields.photos.map(\.file), forward: isRight) else { return false }
            previewed = next
            return true
        }
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            guard let urls = try? result.get() else { return }
            Task { await add(urls.map { (try? Data(contentsOf: $0)) ?? Data() }) }
        }
    }

    // MARK: Pictures

    private var shown: String? { draft.fields.photos.first { $0.file == previewed }?.file ?? draft.fields.photos.first?.file }

    /// Also stops typing, so the arrow keys go on from this photo.
    private func preview(_ file: String?) {
        previewed = file
        NSApp.keyWindow?.makeFirstResponder(nil)
    }

    /// Shows the new photo large. The first in the row is still the main one.
    private func add(_ images: [Data]) async {
        if let added = await draft.add(images, undo: undo) { preview(added) }
    }

    private var pictures: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xl) {
            Group {
                if let shown = draft.fields.photos.first(where: { $0.file == shown })?.shown {
                    StoredImage(file: shown, size: .full).id(shown)
                        .contentShape(.rect)
                        .photoMenu(shown, name: draft.fields.name)
                } else if draft.isNew && !draft.waiting.contains(.photos) {
                    DropArea(text: "Drop a photo here", isTarget: isDropTarget) { isChoosingFile = true }
                        .frame(maxWidth: Theme.Size.missingImage.width, maxHeight: Theme.Size.missingImage.height)
                } else if !draft.isNew {
                    MissingImage()
                        .frame(maxWidth: Theme.Size.missingImage.width, maxHeight: Theme.Size.missingImage.height)
                } else {
                    Color.clear
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.top, Theme.Space.form)
            if draft.waiting.contains(.photos) && draft.fields.photos.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Space.m) {
                    Text("Looking for images").font(Theme.Fonts.control)
                    HStack(spacing: Theme.Space.m) {
                        ForEach(0..<3, id: \.self) { _ in
                            Theme.Colors.paper.frame(width: Theme.Size.photoTile.width, height: Theme.Size.photoTile.height)
                        }
                    }
                    .accessibilityHidden(true)
                }
            } else if !draft.isNew || !draft.fields.photos.isEmpty || draft.isCreatingCover {
                photoRow
            }
        }
        .padding(.horizontal, Theme.Space.form)
        .padding(.bottom, Theme.Space.xxl + Theme.Space.xs)
        .background(Theme.Colors.imageArea)
        .onDrop(of: [.fileURL, .image], isTargeted: $isDropTarget) { providers in
            guard !providers.isEmpty else { return false }
            Task { await add(await DroppedImage.data(from: providers)) }
            return true
        }
    }

    private var photoRow: some View {
        PhotoRow(draft: draft, shown: shown, isDropTarget: isDropTarget, preview: preview, present: { previewed = $0 }, upload: { isChoosingFile = true })
    }

    // MARK: Form

    private func form(showRelated: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            if !notice.isEmpty {
                Text(notice).font(Theme.Fonts.body)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, Theme.Space.m)
            }
            RowLine()
            rows
            row("Related items") {
                RelatedField(draft: draft, items: items, started: showRelated)
            }
            .id("related")
        }
    }

    private var notice: String {
        !draft.message.isEmpty ? draft.message : draft.isReading ? "Reading the shop’s page." : ""
    }

    @ViewBuilder private func waiting(_ part: ItemDraft.Waiting, width: CGFloat, @ViewBuilder content: () -> some View) -> some View {
        if draft.waiting.contains(part) { WaitingBar(width: width) } else { content() }
    }

    private var buyInPicker: some View {
        Picker("Buy in", selection: Binding(get: { draft.fields.buyIn }, set: { draft.pickPlace($0) })) {
            ForEach(BuyIn.allCases) { Text(label($0)).tag($0) }
        }
        .pickerStyle(.inline).labelsHidden()
    }

    /// What an owned item's rows are about is what was bought, so some have other names.
    private var isOwned: Bool { draft.fields.isOwned }

    @ViewBuilder private var rows: some View {
        row("Name") { waiting(.name, width: 200) { field("Name", $draft.fields.name) } }
        row("Brand") { waiting(.brand, width: 120) { field(isOwned ? OwnedField.brand.prompt : "Brand", $draft.fields.brand, name: "Brand").focused($focused, equals: .brand) } }
            .onChange(of: draft.fields.brand) { draft.fillPlace() }
            .id(OwnedField.brand)
        row(isOwned ? "Bought in" : "Buy in") {
            waiting(.buyIn, width: 80) { choice(place, name: isOwned ? "Bought in" : "Buy in") { buyInPicker }.focused($focused, equals: .boughtIn) }
        }
        .id(OwnedField.boughtIn)
        row(isOwned ? "Paid" : "Price") { waiting(.price, width: 80) { PriceField(draft: draft, isFocused: $isPriceFocused) } }.id(OwnedField.paid)
        if isOwned { ownedRows }
        row("Type") { waiting(.type, width: 140) { typeRow } }
        linkRow
        recommendedRow
        row("Description") {
            waiting(.details, width: 260) { field("What it is", $draft.fields.details, name: "Description", lines: 1...8) }
        }
        row("Notes") {
            field(isOwned ? OwnedField.notes.prompt : "Buy secondhand, wait for a sale, anything else", $draft.fields.notes, name: "Notes", lines: 1...8)
                .focused($focused, equals: .notes)
        }
        .id(OwnedField.notes)
    }

    @ViewBuilder private var ownedRows: some View {
        row("Bought") { BoughtDateField(date: $draft.fields.dateBought, prompt: OwnedField.bought.prompt, isOpen: $isPickingDate) }.id(OwnedField.bought)
        row("Size") { field(OwnedField.size.prompt, $draft.fields.size, name: "Size").focused($focused, equals: .size) }.id(OwnedField.size)
        row("Fit") { field(OwnedField.fit.prompt, $draft.fields.fit, name: "Fit", lines: 1...8).focused($focused, equals: .fit) }.id(OwnedField.fit)
    }

    private var linkRow: some View {
        row(isOwned ? "Product page" : "Link") {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                field(isOwned ? OwnedField.link.prompt : "Paste a link", $draft.fields.url, name: isOwned ? "Product page" : "Link")
                    .focused($focused, equals: .link)
                    .onSubmit { draft.readPastedPage() }
                    .onChange(of: draft.fields.url) { old, new in
                        // Typing adds a letter at a time. This many at once were pasted.
                        if new.count > old.count + 8 { draft.readPastedPage() }
                    }
                if !draft.foundOnPage.isEmpty {
                    Text(draft.foundOnPage).font(Theme.Fonts.control).foregroundStyle(Theme.Colors.inkSoft).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .id(OwnedField.link)
    }

    private func label(_ place: BuyIn) -> String { isOwned && place == .anywhere ? "Not set" : place.label }
    private var place: String { label(draft.fields.buyIn) }

    private var recommendedRow: some View {
        row("Recommended by") {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                field("A friend, a newsletter, anyone", $draft.fields.recommendedBy, name: "Recommended by")
                field("Link to the post", $draft.fields.recommendedByURL)
            }
        }
    }

    private func row(_ label: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(label).font(Theme.Fonts.control).foregroundStyle(Theme.Colors.inkSoft)
                    .frame(width: Theme.Size.formLabel, alignment: .leading)
                    .accessibilityHidden(true)
                content().font(Theme.Fonts.body).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, Theme.Space.m)
            .frame(minHeight: Theme.Size.formRow - Theme.Size.line)
            RowLine()
        }
    }

    private func field(_ prompt: String, _ text: Binding<String>, name: String? = nil, lines: ClosedRange<Int>? = nil) -> some View {
        TextField(name ?? prompt, text: text, prompt: Text(prompt).foregroundStyle(Theme.Colors.inkSoft), axis: lines == nil ? .horizontal : .vertical)
            .lineLimit(lines ?? 1...1)
            .textFieldStyle(.plain)
            .labelsHidden()
            .accessibilityLabel(name ?? prompt)
    }

    // MARK: Type

    /// The categories and types in the person's own list, and any others in the collection.
    static func types(of items: [Item], and list: Categories) -> [Categories.Group] {
        list.adding(items.map { Categories.Group(category: $0.category, types: [$0.type]) }).groups
            .map { Categories.Group(category: $0.category, types: $0.types.sorted()) }
            .sorted { $0.category < $1.category }
    }

    @ViewBuilder private var typeRow: some View {
        if isNamingType {
            HStack(spacing: Theme.Space.s) {
                field("Category", $draft.fields.category).frame(maxWidth: 140)
                Text("›")
                field("Type", $draft.fields.type)
            }
        } else {
            let value = [draft.fields.category, draft.fields.type].filter { !$0.isEmpty }.joined(separator: " › ")
            choice(value.isEmpty ? "Choose" : value, name: "Type") {
                ForEach(Self.types(of: items, and: categories), id: \.category) { group in
                    if group.types.isEmpty {
                        Button(group.category) { (draft.fields.category, draft.fields.type) = (group.category, "") }
                    } else {
                        Menu(group.category) {
                            ForEach(group.types, id: \.self) { type in
                                Button(type) { (draft.fields.category, draft.fields.type) = (group.category, type) }
                            }
                        }
                    }
                }
                Divider()
                Button("Something else…") { isNamingType = true }
            }
        }
    }

    private var buttons: some View {
        // An owned item has one more button, which doesn't fit beside the others in the narrowest window.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Space.s) {
                changes
                Spacer(minLength: 0)
                endings
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: Theme.Space.s) { changes }
                HStack(spacing: Theme.Space.s) {
                    Spacer(minLength: 0)
                    endings
                }
            }
        }
        .padding(.top, Theme.Space.l)
        // The saved name, since that's the one the user knows it by.
        .confirmationDialog("Delete “\(draft.item?.name ?? "")”?", isPresented: $isConfirmingDelete) {
            Button("Delete", role: .destructive, action: delete)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Its photos and notes are deleted too. This can’t be undone.")
        }
    }

    @ViewBuilder private var changes: some View {
        if !draft.isNew {
            Button("Delete…") { isConfirmingDelete = true }
                .buttonStyle(TextButtonStyle())
                // Lines the word up with the form's labels.
                .padding(.leading, -Theme.Space.l)
            if draft.fields.isOwned {
                Button("Move to Saved") { if draft.move(toCollection: false) { finish() } }.buttonStyle(TextButtonStyle())
            }
        }
    }

    @ViewBuilder private var endings: some View {
        Button("Cancel") {
            draft.discard()
            finish()
        }
        .buttonStyle(TextButtonStyle())
        if let saved = draft.duplicate {
            Button("Save again") { if draft.save() { finish() } }.buttonStyle(OutlineButtonStyle())
            Button("Open saved item") { open(saved) }.buttonStyle(SolidButtonStyle())
        } else {
            Button("Save") { if draft.save() { finish() } }
                .buttonStyle(SolidButtonStyle())
                .keyboardShortcut("s")
                .disabled(!draft.canSave)
        }
    }
}

/// A menu that looks like the value it holds.
@MainActor private func choice(_ value: String, name: String, @ViewBuilder options: () -> some View) -> some View {
    Menu(content: options) {
        HStack(spacing: Theme.Space.s) {
            Text(value)
            Image(systemName: "chevron.down").font(Theme.Fonts.chevronIcon)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
    .menuStyle(.button).quiet().menuIndicator(.hidden).fixedSize()
    .accessibilityLabel(name)
    .accessibilityValue(value)
}

/// The price, which turns into boxes for an amount and a currency when it's clicked.
struct PriceField: View {
    @Bindable var draft: ItemDraft
    @FocusState.Binding var isFocused: Bool
    /// Shown after the price in place of how it was converted.
    var hint: String?

    @ViewBuilder var body: some View {
        if draft.isEditingPrice {
            HStack(spacing: Theme.Space.s) {
                choice(draft.priceCurrency, name: "Currency") {
                    Picker("Currency", selection: $draft.priceCurrency) {
                        ForEach(currencies, id: \.self) { Text($0).tag($0) }
                    }
                    .pickerStyle(.inline).labelsHidden()
                }
                .padding(.horizontal, Theme.Space.s)
                .frame(height: Theme.Size.priceField)
                .border(Theme.Colors.ink, width: Theme.Size.line)
                .task(id: draft.priceCurrency) { await draft.loadRate(ShopReader.live.rate) }
                TextField("Price", text: $draft.priceText, prompt: Text(""))
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    .font(Theme.Fonts.formPrice)
                    .padding(.horizontal, Theme.Space.s)
                    .frame(width: 100, height: Theme.Size.priceField)
                    .border(Theme.Colors.ink, width: Theme.Size.outline)
                    .focused($isFocused)
                    .onSubmit { draft.keepPrice() }
                    .onExitCommand { draft.putOldPriceBack() }
                    // A moment later, or the form gives the cursor to its first field instead.
                    .task {
                        try? await Task.sleep(for: .milliseconds(50))
                        isFocused = true
                    }
                    .onChange(of: isFocused) { _, isFocused in
                        if !isFocused { draft.keepPrice() }
                    }
                if case .some(.some(let price)) = draft.typedPrice, price.originalCurrency != "USD" {
                    Text(price.usd.map { "is \(Prices.wholeDollars($0))" } ?? "Converts when you’re back online")
                        .font(Theme.Fonts.control).foregroundStyle(Theme.Colors.inkSoft)
                }
            }
            // The boxes are taller than text, and the row shouldn't grow when they appear.
            .padding(.vertical, -Theme.Space.s)
        } else {
            Button { draft.startEditingPrice() } label: { PriceText(price: draft.fields.price, hint: hint) }
                .quiet()
                .accessibilityHint("Edits the price")
        }
    }

    private var currencies: [String] {
        let common = ["USD", "GBP", "EUR", "JPY", "CAD", "AUD", "CHF", "SEK", "DKK", "NOK"]
        return common.contains(draft.priceCurrency) ? common : [draft.priceCurrency] + common
    }
}

/// The price as plain text, underlined when pointed at.
private struct PriceText: View {
    let price: PriceDetails?
    let hint: String?
    @State private var isHovering = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
            if let price {
                Text(Prices.main(price)).font(Theme.Fonts.formPrice).underline(isHovering)
                if let note = hint ?? Prices.conversionNote(price) {
                    Text(note).font(Theme.Fonts.control).foregroundStyle(Theme.Colors.inkSoft)
                }
            } else {
                Text("Add a price").underline(isHovering).foregroundStyle(Theme.Colors.inkSoft)
            }
        }
        .contentShape(.rect)
        .onHover { isHovering = $0 }
    }
}

/// Reads what was dropped: a file from Finder, or an image dragged out of another app.
enum DroppedImage {
    /// In the order they were dropped. One that can't be read is empty.
    static func data(from providers: [NSItemProvider]) async -> [Data] {
        var images: [Data] = []
        for provider in providers { images.append(await data(from: provider) ?? Data()) }
        return images
    }

    static func data(from provider: NSItemProvider) async -> Data? {
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            let url: URL? = await withCheckedContinuation { continuation in
                _ = provider.loadObject(ofClass: URL.self) { url, _ in continuation.resume(returning: url) }
            }
            if let url, url.isFileURL { return try? Data(contentsOf: url) }
        }
        return await withCheckedContinuation { continuation in
            _ = provider.loadDataRepresentation(for: .image) { data, _ in continuation.resume(returning: data) }
        }
    }
}
