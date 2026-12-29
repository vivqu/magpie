import MagpieCore
import SwiftData
import SwiftUI

struct SettingsWindow: View {
    var container: ModelContainer?
    /// How tall it can be on this screen. Past that, it scrolls.
    var room = (NSScreen.main?.visibleFrame.height ?? 800) - Theme.Size.settingsTitleBar
    @State private var height: CGFloat?

    var body: some View {
        ScrollView {
            rows.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: Theme.Size.settingsWidth, height: min(height ?? room, room))
        .background(Theme.Colors.paper)
        .tint(Theme.Colors.ink)
        .navigationTitle("Settings")
        .onAppear { OpenWork.settings.set(true) }
        .onDisappear { OpenWork.settings.set(false) }
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(Theme.Fonts.controlSelected)
            .padding(.bottom, Theme.Space.m)
            .accessibilityAddTraits(.isHeader)
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading("API Keys")
            RowLine().overlay(alignment: .topTrailing) { WalkingMagpie() }
            KeyRow(name: "Claude API key", store: .claudeKey, note: "Kept in your Mac’s Keychain. It’s only used to contact Claude.") {
                await ClaudeKeyCheck.check($0).message
            }
            RowLine()
            KeyRow(name: "OpenAI API key", store: .openAIKey,
                   note: "Kept in your Mac’s Keychain. Only used to remove photo backgrounds and create cover photos, when you click.", isForSparkle: true) {
                await OpenAIKeyCheck.message(for: $0)
            }
            RowLine()
            heading("Maggie").padding(.top, Theme.Space.xxl)
            RowLine()
            ShopPagesRow()
            RowLine()
            CostRow()
            RowLine()
            if let container {
                PhotosRow().modelContainer(container)
                RowLine()
                CSVRow().modelContainer(container)
                RowLine()
                BackupRow().modelContainer(container)
                RowLine()
                CollectedRow().modelContainer(container)
                RowLine()
            }
        }
        .foregroundStyle(Theme.Colors.ink)
        .padding(Theme.Space.xxl)
        .frame(width: Theme.Size.settingsWidth)
    }
}

private struct ShopPagesRow: View {
    @AppStorage(MaggieSettings.sendsPagesKey) private var isOn = true

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text("Shop pages")
                .font(Theme.Fonts.control)
                .foregroundStyle(Theme.Colors.inkSoft)
                .frame(width: Theme.Size.settingsLabel, alignment: .leading)
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Toggle("Send shop pages to Claude", isOn: $isOn)
                    .toggleStyle(.checkbox)
                    .font(Theme.Fonts.body)
                Text("When you add a link, Maggie sends the page’s text, link and photos, and the names of your categories, to Claude to fill in what’s missing and choose which photos to keep. \(RelatedFinder.isOn ? "After you save an item from a link, Maggie also sends the names, brands, types and descriptions of your saved items, to find related ones. Your own photos and your notes are never sent to Claude." : "Your own photos, the items in your collection and your notes are never sent to Claude.")")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, Theme.Space.l)
    }
}

private struct PhotosRow: View {
    @Environment(\.modelContext) private var context
    private let photos = MissingPhotos.shared

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text("Photos")
                .font(Theme.Fonts.control)
                .foregroundStyle(Theme.Colors.inkSoft)
                .frame(width: Theme.Size.settingsLabel, alignment: .leading)
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                HStack(spacing: Theme.Space.l) {
                    Text(status)
                    Spacer()
                    if photos.isRunning {
                        Button("Stop") { photos.stop() }.quiet()
                    } else {
                        Button("Download missing photos") { photos.start(context) }
                            .quiet()
                            .foregroundStyle(photos.count.missing == 0 ? Theme.Colors.inkSoft : Theme.Colors.ink)
                            .disabled(photos.count.missing == 0)
                    }
                }
                .font(Theme.Fonts.body)
                Group {
                    if photos.count.backupOnly > 0 {
                        Text("\(photos.count.backupOnly) more that you added yourself can only come back from a backup.")
                    }
                    if !photos.failed.isEmpty, !photos.isRunning {
                        Text("Couldn’t download photos for: \(photos.failed.joined(separator: ", ")).")
                    }
                    Text("For a new Mac. Photos already here are never replaced.")
                }
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, Theme.Space.l)
        .onAppear { photos.check(context) }
    }

    private var status: String {
        if photos.isRunning { return "\(photos.done) of \(photos.total) downloaded" }
        if photos.count.missing > 0 { return "\(photos.count.missing) missing" }
        return photos.count.backupOnly > 0 ? "None to download" : "All here"
    }
}

private struct CostRow: View {
    @State private var usage = ClaudeUsage()
    @State private var images = ImageUsage()

    private func text(_ dollars: Decimal) -> String { dollars.formatted(.currency(code: "USD").locale(Locale(identifier: "en_US"))) }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text("Cost this month")
                .font(Theme.Fonts.control)
                .foregroundStyle(Theme.Colors.inkSoft)
                .frame(width: Theme.Size.settingsLabel, alignment: .leading)
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Text("About \(text(usage.dollars + images.dollars))")
                    .font(Theme.Fonts.body)
                Text(images.requests == 0 ? "Estimated from the tokens Claude counted and its published price. Your Claude Console has the exact bill."
                    : "Claude \(text(usage.dollars)), OpenAI \(text(images.dollars)) for \(images.requests) photo\(images.requests == 1 ? "" : "s"). Estimated from the tokens they counted and their published prices.")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, Theme.Space.l)
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            refresh()
        }
    }

    private func refresh() { (usage, images) = (UsageLog.shared.usage(), UsageLog.images.usage()) }
}

/// How many items are in the collection. It follows along when one is added or deleted.
struct CollectedRow: View {
    @Query private var items: [Item]

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text("Items collected")
                .font(Theme.Fonts.control)
                .foregroundStyle(Theme.Colors.inkSoft)
                .frame(width: Theme.Size.settingsLabel, alignment: .leading)
            Text(items.count, format: .number)
                .font(Theme.Fonts.body)
        }
        .padding(.vertical, Theme.Space.l)
        .accessibilityElement(children: .combine)
    }
}

/// What Settings should go to when it opens.
@MainActor @Observable
final class SettingsTarget {
    static let shared = SettingsTarget()
    var wantsOpenAIKey = false
}

/// A key for one service: pasted, kept in the Keychain and checked once.
private struct KeyRow: View {
    let name: String
    let store: KeychainStore
    let note: String
    /// Whether a sparkle without a key leads here.
    var isForSparkle = false
    /// Asks the service whether the key works, and gives back what to show.
    let check: @Sendable (String) async -> String
    @State private var isSaved = false
    @State private var isReplacing = false
    @State private var isChecking = false
    @State private var isConfirmingRemove = false
    @State private var entry = ""
    @State private var message = ""
    @FocusState private var isFieldFocused: Bool

    private var key: String { entry.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(name)
                .font(Theme.Fonts.control)
                .foregroundStyle(Theme.Colors.inkSoft)
                .frame(width: Theme.Size.settingsLabel, alignment: .leading)
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                HStack(spacing: Theme.Space.l) {
                    if isSaved && !isReplacing { savedKey } else { keyField }
                }
                .font(Theme.Fonts.body)
                if !message.isEmpty {
                    Text(message).font(Theme.Fonts.caption)
                }
                Text(note)
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, Theme.Space.l)
        .onAppear(perform: refresh)
        // Opened from a sparkle, the cursor is already where the key goes.
        .task(id: SettingsTarget.shared.wantsOpenAIKey) {
            guard isForSparkle, SettingsTarget.shared.wantsOpenAIKey else { return }
            // Not cleared before the wait: that would start this again and cancel the wait.
            if (try? await Task.sleep(for: .milliseconds(150))) != nil { isFieldFocused = true }
            SettingsTarget.shared.wantsOpenAIKey = false
        }
        .onDisappear {
            entry = ""
            message = ""
            isReplacing = false
        }
        .confirmationDialog("Remove the \(name) from this Mac?", isPresented: $isConfirmingRemove) {
            Button("Remove", role: .destructive, action: remove)
        }
    }

    @ViewBuilder private var savedKey: some View {
        Text(String(repeating: "•", count: 16))
            .accessibilityLabel("Key saved")
        Spacer()
        Button("Replace") {
            message = ""
            isReplacing = true
            isFieldFocused = true
        }
        .quiet()
        .disabled(isChecking)
        Button("Remove") { isConfirmingRemove = true }
            .quiet()
            .disabled(isChecking)
    }

    @ViewBuilder private var keyField: some View {
        SecureField(name, text: $entry, prompt: Text("Paste your key").foregroundStyle(Theme.Colors.inkSoft))
            .labelsHidden()
            .textFieldStyle(.plain)
            .focused($isFieldFocused)
            .onSubmit(save)
        if isReplacing {
            Button("Cancel") {
                entry = ""
                isReplacing = false
            }
            .quiet()
        }
        Button("Save", action: save)
            .quiet()
            .fontWeight(.semibold)
            .foregroundStyle(key.isEmpty ? Theme.Colors.inkSoft : Theme.Colors.ink)
            .disabled(key.isEmpty)
    }

    /// Only asks whether there is a key. The key itself is never read back into this window.
    private func refresh() {
        do { isSaved = try store.exists() } catch { message = "Couldn’t open the Keychain. \(error.localizedDescription)" }
    }

    private func save() {
        guard !key.isEmpty else { return }
        let newKey = key
        do {
            try store.save(newKey)
        } catch {
            message = "Couldn’t save to the Keychain. \(error.localizedDescription)"
            return
        }
        entry = ""
        isReplacing = false
        isSaved = true
        isChecking = true
        message = "Checking the key…"
        Task {
            message = await check(newKey)
            isChecking = false
        }
    }

    private func remove() {
        do {
            try store.remove()
            isSaved = false
            message = ""
        } catch {
            message = "Couldn’t remove the key. \(error.localizedDescription)"
        }
    }
}
