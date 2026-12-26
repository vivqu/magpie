import MagpieCore
import SwiftUI
import UniformTypeIdentifiers

/// The first add screen: paste a link, drop photos, or both. Only Continue goes on.
struct AddPage: View {
    @Bindable var find: NewFind
    /// Called with a tidied link, or nil when there are only photos.
    let goOn: (String?) -> Void
    @State private var isChoosingFile = false
    @State private var isDropTarget = false
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("What did you find?")
                .font(Theme.Fonts.question)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: Theme.Space.l) {
                TextField("Link", text: $find.link, prompt: Text("Paste a link").foregroundStyle(Theme.Colors.inkSoft))
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    .font(Theme.Fonts.link)
                    .focused($isFocused)
                    .onSubmit(go)
                Button("Continue", action: go)
                    .quiet()
                    .font(Theme.Fonts.bodyStrong)
                    .foregroundStyle(find.canContinue ? Theme.Colors.ink : Theme.Colors.inkSoft)
                    .disabled(!find.canContinue)
            }
            .padding(.top, Theme.Space.form)
            .padding(.bottom, Theme.Space.l)
            Theme.Colors.ink.frame(height: Theme.Size.line)
            Text(find.message).font(Theme.Fonts.control)
                .frame(height: Theme.Space.form, alignment: .leading)
            PhotoBox(find: find, isTarget: isDropTarget) { isChoosingFile = true }
                .frame(height: Theme.Size.addDropArea)
        }
        .foregroundStyle(Theme.Colors.ink)
        .frame(width: Theme.Size.addColumn)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(.rect)
        .onDrop(of: [.fileURL, .image], isTargeted: $isDropTarget) { providers in
            guard !providers.isEmpty else { return false }
            find.add { await DroppedImage.data(from: providers) }
            return true
        }
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            if let urls = try? result.get() { find.add { urls.map { (try? Data(contentsOf: $0)) ?? Data() } } }
        }
        .task { isFocused = true }
    }

    private func go() {
        guard find.canContinue else { return }
        guard !find.isRemovingBackgrounds else {
            find.message = ItemDraft.stillRemoving
            return
        }
        if find.hasNoLink { return goOn(nil) }
        guard let link = WebLink.tidy(find.link), let url = URL(string: link), WebFetcher.publicLink(url) != nil else {
            find.message = "That isn’t a web address."
            return
        }
        goOn(link)
    }
}
