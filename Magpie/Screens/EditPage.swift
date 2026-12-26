import AppKit
import MagpieCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct EditPage: View {
    @Bindable var draft: ItemDraft
    let finish: () -> Void
    let delete: () -> Void
    @State private var isConfirmingDelete = false
    @Query private var items: [Item]
    @State private var isNamingType = false
    @State private var isChoosingFile = false
    @State private var isDropTarget = false
    @FocusState private var isPriceFocused: Bool

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                pictures.frame(width: proxy.size.width / 2)
                VStack(spacing: 0) {
                    ScrollView { form.padding(.top, Theme.Space.xxl + Theme.Space.xs) }
                        .scrollBounceBehavior(.basedOnSize)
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
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.image]) { result in
            guard let url = try? result.get() else { return }
            Task { await draft.add((try? Data(contentsOf: url)) ?? Data()) }
        }
    }

    // MARK: Pictures

    private var pictures: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xl) {
            Group {
                if let main = draft.fields.mainPhoto {
                    StoredImage(file: main, size: .full).id(main)
                } else {
                    MissingImage()
                        .frame(maxWidth: Theme.Size.missingImage.width, maxHeight: Theme.Size.missingImage.height)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.top, Theme.Space.form)
            HStack(spacing: Theme.Space.m) {
                ForEach(Array(draft.fields.photos.enumerated()), id: \.element.id) { index, photo in
                    Button { draft.fields.mainPhoto = photo.file } label: {
                        PhotoTile(file: photo.file, isSelected: photo.file == draft.fields.mainPhoto)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Show photo \(index + 1) first")
                    .contextMenu { Button("Remove photo") { draft.remove(photo) } }
                }
                Button { isChoosingFile = true } label: {
                    Text("Upload").font(Theme.Fonts.caption)
                        .frame(width: Theme.Size.photoTile.width, height: Theme.Size.photoTile.height)
                        .overlay {
                            Rectangle().strokeBorder(isDropTarget ? Theme.Colors.ink : Theme.Colors.edge,
                                                     style: StrokeStyle(lineWidth: Theme.Size.line, dash: [4, 3]))
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help("Choose an image, or drop one anywhere on this side")
            }
        }
        .padding(.horizontal, Theme.Space.form)
        .padding(.bottom, Theme.Space.xxl + Theme.Space.xs)
        .background(Theme.Colors.imageArea)
        .onDrop(of: [.fileURL, .image], isTargeted: $isDropTarget) { providers in
            guard let provider = providers.first else { return false }
            Task { await draft.add(await DroppedImage.data(from: provider) ?? Data()) }
            return true
        }
    }

    // MARK: Form

    private var form: some View {
        VStack(spacing: 0) {
            if !draft.message.isEmpty {
                Text(draft.message).font(Theme.Fonts.body)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, Theme.Space.m)
            }
            RowLine()
            row("Name") { field("Name", $draft.fields.name) }
            row("Brand") { field("Brand", $draft.fields.brand) }
            row("Buy in") {
                choice(draft.fields.buyIn.label, name: "Buy in") {
                    Picker("Buy in", selection: $draft.fields.buyIn) {
                        ForEach(BuyIn.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.inline).labelsHidden()
                }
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
        TextField(name ?? prompt, text: text, prompt: Text(prompt), axis: lines == nil ? .horizontal : .vertical)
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
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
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
                TextField("Price", text: $draft.priceText, prompt: Text(""))
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    .font(Theme.Fonts.filterValue)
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
                    Text(price.usd.map { "is \(Prices.wholeDollars($0))" } ?? "Not converted to dollars yet")
                        .font(Theme.Fonts.control).foregroundStyle(Theme.Colors.inkSoft)
                }
            }
            // The boxes are taller than text, and the row shouldn't grow when they appear.
            .padding(.vertical, -Theme.Space.s)
        } else {
            Button { draft.startEditingPrice() } label: { PriceText(price: draft.fields.price) }
                .buttonStyle(.plain)
                .accessibilityHint("Edits the price")
        }
    }

    private var currencies: [String] {
        let common = ["USD", "GBP", "EUR", "JPY", "CAD", "AUD", "CHF", "SEK", "DKK", "NOK"]
        return common.contains(draft.priceCurrency) ? common : [draft.priceCurrency] + common
    }

    // MARK: Type

    @ViewBuilder private var typeRow: some View {
        if isNamingType {
            HStack(spacing: Theme.Space.s) {
                field("Category", $draft.fields.category).frame(maxWidth: 140)
                Text("›")
                field("Type", $draft.fields.type)
            }
        } else {
            let value = [draft.fields.category, draft.fields.type].filter { !$0.isEmpty }.joined(separator: " › ")
            choice(value, name: "Type") {
                let types = Dictionary(grouping: items, by: \.category).mapValues { Set($0.map(\.type)).subtracting([""]).sorted() }
                ForEach(types.keys.sorted(), id: \.self) { category in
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
            Button("Delete…") { isConfirmingDelete = true }
                .buttonStyle(TextButtonStyle())
                // Lines the word up with the form's labels.
                .padding(.leading, -Theme.Space.l)
            Spacer()
            Button("Cancel") {
                draft.discard()
                finish()
            }
            .buttonStyle(TextButtonStyle())
            Button("Save") { if draft.save() { finish() } }
                .buttonStyle(SolidButtonStyle())
                .keyboardShortcut("s")
        }
        .padding(.top, Theme.Space.l)
        // The saved name, since that's the one Vivian knows it by.
        .confirmationDialog("Delete “\(draft.item.name)”?", isPresented: $isConfirmingDelete) {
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
