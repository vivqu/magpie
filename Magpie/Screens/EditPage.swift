import AppKit
import MagpieCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// The form for an item: every field when editing, and fewer when checking a new one.
struct EditPage: View {
    @Bindable var draft: ItemDraft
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
    @State private var isChoosingFile = false
    @State private var isDropTarget = false
    @FocusState private var isPriceFocused: Bool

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
                        .scrollBounceBehavior(.basedOnSize)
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
            } else if !draft.isNew || !draft.fields.photos.isEmpty {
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
        PhotoRow(draft: draft, shown: shown, isDropTarget: isDropTarget, preview: preview, upload: { isChoosingFile = true })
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
            if draft.isNew { newRows } else { editRows }
            row("Related items") {
                RelatedField(draft: draft, items: items, started: showRelated)
            }
            .id("related")
        }
    }

    private var notice: String {
        !draft.message.isEmpty ? draft.message : draft.isReading ? "Reading the shop’s page." : ""
    }

    @ViewBuilder private var newRows: some View {
        row("Name") { waiting(.name, width: 200) { field("What is it?", $draft.fields.name, name: "Name") } }
        row("Brand") {
            waiting(.brand, width: 120) {
                HStack(spacing: Theme.Space.s) {
                    field("Who makes it?", $draft.fields.brand, name: "Brand")
                        .fixedSize(horizontal: draft.fields.buyIn.tag != nil && draft.fields.brand.count < 40, vertical: false)
                    if draft.fields.buyIn.tag != nil {
                        Menu { buyInPicker } label: { TagLabel(place: draft.fields.buyIn) }
                            .menuStyle(.button).quiet().menuIndicator(.hidden).fixedSize()
                            .accessibilityLabel("Buy in")
                            .accessibilityValue(draft.fields.buyIn.label)
                    }
                }
            }
        }
        row("Price") { waiting(.price, width: 80) { priceRow } }
        row("Type") { waiting(.type, width: 140) { typeRow } }
        row("Recommended by") {
            field("A friend, or paste a link to the post", $draft.fields.recommendedBy, name: "Recommended by")
        }
        row("Description") {
            waiting(.details, width: 260) { field("Optional", $draft.fields.details, name: "Description", lines: 1...8) }
        }
        row("Notes") { field("Buy secondhand, wait for a sale, anything else", $draft.fields.notes, name: "Notes", lines: 1...8) }
    }

    @ViewBuilder private func waiting(_ part: ItemDraft.Waiting, width: CGFloat, @ViewBuilder content: () -> some View) -> some View {
        if draft.waiting.contains(part) { WaitingBar(width: width) } else { content() }
    }

    private var buyInPicker: some View {
        Picker("Buy in", selection: $draft.fields.buyIn) {
            ForEach(BuyIn.allCases) { Text($0.label).tag($0) }
        }
        .pickerStyle(.inline).labelsHidden()
    }

    private var editRows: some View {
        Group {
            row("Name") { field("Name", $draft.fields.name) }
            row("Brand") { field("Brand", $draft.fields.brand) }
            row("Buy in") {
                choice(draft.fields.buyIn.label, name: "Buy in") { buyInPicker }
            }
            row("Price") { priceRow }
            row("Type") { typeRow }
            row("Link") { field("Paste a link", $draft.fields.url, name: "Link") }
            row("Recommended by") {
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    field("A friend, a newsletter, anyone", $draft.fields.recommendedBy, name: "Recommended by")
                    field("Link to the post", $draft.fields.recommendedByURL)
                }
            }
            row("Description") { field("What it is", $draft.fields.details, name: "Description", lines: 1...8) }
            row("Notes") { field("Buy secondhand, wait for a sale, anything else", $draft.fields.notes, name: "Notes", lines: 1...8) }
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

    private func choice(_ value: String, name: String, @ViewBuilder options: () -> some View) -> some View {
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

    // MARK: Price

    @ViewBuilder private var priceRow: some View {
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
                    .focused($isPriceFocused)
                    .onSubmit { draft.keepPrice() }
                    .onExitCommand { draft.putOldPriceBack() }
                    // A moment later, or the form gives the cursor to its first field instead.
                    .task {
                        try? await Task.sleep(for: .milliseconds(50))
                        isPriceFocused = true
                    }
                    .onChange(of: isPriceFocused) { _, isFocused in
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
            Button { draft.startEditingPrice() } label: { PriceText(price: draft.fields.price) }
                .quiet()
                .accessibilityHint("Edits the price")
        }
    }

    private var currencies: [String] {
        let common = ["USD", "GBP", "EUR", "JPY", "CAD", "AUD", "CHF", "SEK", "DKK", "NOK"]
        return common.contains(draft.priceCurrency) ? common : [draft.priceCurrency] + common
    }

    // MARK: Type

    /// The types in the collection, and Cookbooks, which Vivian asked for before anything had it.
    static func types(of items: [Item]) -> [String: [String]] {
        var types = Dictionary(grouping: items, by: \.category).mapValues { Set($0.map(\.type)).subtracting([""]) }
        types["Hobbies", default: []].insert("Cookbooks")
        return types.mapValues { $0.sorted() }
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
                let types = Self.types(of: items)
                ForEach(types.keys.filter { !$0.isEmpty }.sorted(), id: \.self) { category in
                    Menu(category) {
                        ForEach(types[category] ?? [], id: \.self) { type in
                            Button(type) { (draft.fields.category, draft.fields.type) = (category, type) }
                        }
                    }
                }
                Divider()
                Button("Something else…") { isNamingType = true }
            }
        }
    }

    private var buttons: some View {
        HStack(spacing: Theme.Space.s) {
            if !draft.isNew {
                Button("Delete…") { isConfirmingDelete = true }
                    .buttonStyle(TextButtonStyle())
                    // Lines the word up with the form's labels.
                    .padding(.leading, -Theme.Space.l)
            }
            Spacer()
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
        .padding(.top, Theme.Space.l)
        // The saved name, since that's the one Vivian knows it by.
        .confirmationDialog("Delete “\(draft.item?.name ?? "")”?", isPresented: $isConfirmingDelete) {
            Button("Delete", role: .destructive, action: delete)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Its photos and notes are deleted too. This can’t be undone.")
        }
    }
}

/// The price as plain text, underlined when pointed at.
private struct PriceText: View {
    let price: PriceDetails?
    @State private var isHovering = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.m) {
            if let price {
                Text(Prices.main(price)).font(Theme.Fonts.formPrice).underline(isHovering)
                if let note = Prices.conversionNote(price) {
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
