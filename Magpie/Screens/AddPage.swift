import MagpieCore
import SwiftUI
import UniformTypeIdentifiers

/// The first add screen: paste a link, or drop a photo.
struct AddPage: View {
    /// Called with a tidied link.
    let addLink: (String) -> Void
    let addPhoto: (Data) -> Void
    @State private var text = ""
    @State private var message = ""
    @State private var isChoosingFile = false
    @State private var isDropTarget = false
    @FocusState private var isFocused: Bool

    private var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("What did you find?")
                .font(Theme.Fonts.question)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: Theme.Space.l) {
                TextField("Link", text: $text, prompt: Text("Paste a link"))
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    .font(Theme.Fonts.link)
                    .focused($isFocused)
                    .onSubmit(go)
                Button("Continue", action: go)
                    .buttonStyle(.plain)
                    .font(Theme.Fonts.filterValue)
                    .foregroundStyle(isEmpty ? Theme.Colors.edge : Theme.Colors.ink)
                    .disabled(isEmpty)
            }
            .padding(.top, Theme.Space.form)
            .padding(.bottom, Theme.Space.l)
            Theme.Colors.ink.frame(height: Theme.Size.line)
            Text(message).font(Theme.Fonts.control)
                .frame(height: Theme.Space.form, alignment: .leading)
            DropArea(text: "Or drop a photo here", isTarget: isDropTarget) { isChoosingFile = true }
                .frame(height: Theme.Size.addDropArea)
        }
        .foregroundStyle(Theme.Colors.ink)
        .frame(width: Theme.Size.addColumn)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(.rect)
        .onDrop(of: [.fileURL, .image], isTargeted: $isDropTarget) { providers in
            guard let provider = providers.first else { return false }
            Task { addPhoto(await DroppedImage.data(from: provider) ?? Data()) }
            return true
        }
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.image]) { result in
            if let url = try? result.get() { addPhoto((try? Data(contentsOf: url)) ?? Data()) }
        }
        .task { isFocused = true }
        .onChange(of: text) { message = "" }
    }

    private func go() {
        guard !isEmpty else { return }
        guard let link = WebLink.tidy(text), let url = URL(string: link), WebFetcher.publicLink(url) != nil else {
            message = "That isn’t a web address."
            return
        }
        addLink(link)
    }
}
