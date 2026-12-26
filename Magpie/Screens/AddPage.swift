import MagpieCore
import SwiftUI
import UniformTypeIdentifiers

/// The first add screen: paste a link, or drop a photo.
struct AddPage: View {
    /// Called with a tidied link.
    let addLink: (String) -> Void
    let addPhotos: ([Data]) -> Void
    @State private var text = ""
    @State private var message = ""
    @State private var isChoosingFile = false
    @State private var isDropTarget = false
    /// Shown in the box for a moment before the next page opens.
    @State private var dropped: CGImage?
    @State private var taking: Task<Void, Never>?
    @FocusState private var isFocused: Bool

    private var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("What did you find?")
                .font(Theme.Fonts.question)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: Theme.Space.l) {
                TextField("Link", text: $text, prompt: Text("Paste a link").foregroundStyle(Theme.Colors.inkSoft))
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    .font(Theme.Fonts.link)
                    .focused($isFocused)
                    .onSubmit(go)
                Button("Continue", action: go)
                    .quiet()
                    .font(Theme.Fonts.bodyStrong)
                    .foregroundStyle(isEmpty ? Theme.Colors.inkSoft : Theme.Colors.ink)
                    .disabled(isEmpty)
            }
            .padding(.top, Theme.Space.form)
            .padding(.bottom, Theme.Space.l)
            Theme.Colors.ink.frame(height: Theme.Size.line)
            Text(message).font(Theme.Fonts.control)
                .frame(height: Theme.Space.form, alignment: .leading)
            PhotoBox(photo: dropped, isTarget: isDropTarget) { isChoosingFile = true }
                .frame(height: Theme.Size.addDropArea)
        }
        .foregroundStyle(Theme.Colors.ink)
        .frame(width: Theme.Size.addColumn)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(.rect)
        .onDrop(of: [.fileURL, .image], isTargeted: $isDropTarget) { providers in
            guard !providers.isEmpty else { return false }
            return take { await DroppedImage.data(from: providers) }
        }
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            if let urls = try? result.get() { take { urls.map { (try? Data(contentsOf: $0)) ?? Data() } } }
        }
        .task { isFocused = true }
        .onDisappear { taking?.cancel() }
        .onChange(of: text) { message = "" }
    }

    /// Shows the first photo while the magpie peeks out, then goes on. Photos that can't be read go straight on, and the
    /// next page says so. Leaving the page stops it.
    @discardableResult
    private func take(_ load: @escaping @MainActor () async -> [Data]) -> Bool {
        guard taking == nil else { return false }
        taking = Task {
            let photos = await load()
            if let photo = await PhotoBox.preview(photos), !Task.isCancelled {
                dropped = photo
                try? await Task.sleep(for: PhotoBox.pause)
            }
            if !Task.isCancelled { addPhotos(photos) }
            taking = nil
        }
        return true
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
