import MagpieCore
import SwiftUI

extension KeychainStore {
    static let claudeKey = KeychainStore(service: "com.vivqu.Magpie", account: "Claude API key")
}

struct SettingsWindow: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Maggie")
                .font(Theme.Fonts.controlSelected)
                .padding(.bottom, Theme.Space.m)
                .accessibilityAddTraits(.isHeader)
            RowLine()
            ClaudeKeyRow()
            RowLine()
        }
        .foregroundStyle(Theme.Colors.ink)
        .padding(Theme.Space.xxl)
        .frame(width: Theme.Size.settingsWidth)
        .background(Theme.Colors.paper)
        .navigationTitle("Settings")
    }
}

private struct RowLine: View {
    var body: some View {
        Theme.Colors.line.frame(height: Theme.Size.line)
    }
}

private struct ClaudeKeyRow: View {
    @State private var isSaved = false
    @State private var isReplacing = false
    @State private var isChecking = false
    @State private var isConfirmingRemove = false
    @State private var entry = ""
    @State private var message = ""
    @FocusState private var isFieldFocused: Bool

    private let store = KeychainStore.claudeKey
    private var key: String { entry.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text("Claude API key")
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
                Text("Kept in your Mac’s Keychain. It’s only used to contact Claude.")
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.inkSoft)
            }
        }
        .padding(.vertical, Theme.Space.l)
        .onAppear(perform: refresh)
        .onDisappear {
            entry = ""
            message = ""
            isReplacing = false
        }
        .confirmationDialog("Remove the Claude API key from this Mac?", isPresented: $isConfirmingRemove) {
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
        .buttonStyle(.plain)
        .disabled(isChecking)
        Button("Remove") { isConfirmingRemove = true }
            .buttonStyle(.plain)
            .disabled(isChecking)
    }

    @ViewBuilder private var keyField: some View {
        SecureField("Claude API key", text: $entry, prompt: Text("Paste your key"))
            .labelsHidden()
            .textFieldStyle(.plain)
            .focused($isFieldFocused)
            .onSubmit(save)
        if isReplacing {
            Button("Cancel") {
                entry = ""
                isReplacing = false
            }
            .buttonStyle(.plain)
        }
        Button("Save", action: save)
            .buttonStyle(.plain)
            .fontWeight(.semibold)
            .foregroundStyle(key.isEmpty ? Theme.Colors.edge : Theme.Colors.ink)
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
            message = await ClaudeKeyCheck.check(newKey).message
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
