import AppKit
import MagpieCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// A Settings row with a label on the left, a status with its buttons, and small text underneath.
private struct FileRow<Buttons: View>: View {
    let label: String
    let status: String
    let note: String
    @ViewBuilder let buttons: Buttons

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(label)
                .font(Theme.Fonts.control)
                .foregroundStyle(Theme.Colors.inkSoft)
                .frame(width: Theme.Size.settingsLabel, alignment: .leading)
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                HStack(spacing: Theme.Space.l) { buttons }
                    .font(Theme.Fonts.body)
                if !status.isEmpty {
                    Text(status).font(Theme.Fonts.caption).fixedSize(horizontal: false, vertical: true)
                }
                Text(note)
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, Theme.Space.l)
    }
}

struct CSVRow: View {
    @Environment(\.modelContext) private var context
    @State private var list = ListImport()
    /// The question waits until the sheet is gone.
    @State private var isSheetUp = false

    var body: some View {
        FileRow(label: "CSV file", status: list.status,
                note: "One table with every item, its price, notes, photo links and related items. Importing only adds items you don’t have, and never changes one you do.") {
            Button("Export…", action: export).quiet()
            Button("Import…") { list.choose(context) }.quiet()
        }
        .sheet(isPresented: Binding { list.issue != nil } set: { if !$0 { list.issue = nil } }, onDismiss: { isSheetUp = false }) {
            if let issue = list.issue { IssueSheet(issue: issue, list: list).onAppear { isSheetUp = true } }
        }
        .asksBeforeAdding(list, waits: isSheetUp)
    }

    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "Magpie \(Date.now.formatted(.iso8601.year().month().day())).csv"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Data(CollectionFile.text(in: context).utf8).write(to: url, options: .atomic)
            list.status = "Saved \(url.lastPathComponent)."
        } catch {
            list.status = "Couldn’t save the file. \(error.localizedDescription)"
        }
    }
}

struct BackupRow: View {
    @Environment(\.modelContext) private var context
    @State private var status = ""
    @State private var isBusy = false
    @State private var chosen: (url: URL, contents: Backup.Contents)?

    var body: some View {
        FileRow(label: "Backup", status: status,
                note: "A folder with everything, photos you added yourself included. Keep one on another disk. Your API keys aren’t in it.") {
            Button("Back up…", action: backUp).quiet().disabled(isBusy)
            Button("Restore…", action: choose).quiet().disabled(isBusy)
        }
        .confirmationDialog("Replace your collection with this backup?", isPresented: Binding { chosen != nil } set: { if !$0 { chosen = nil } }) {
            if let chosen { Button("Restore and Reopen") { restore(chosen.url) } }
        } message: {
            if let chosen { Text(details(chosen.contents)) }
        }
    }

    private func details(_ contents: Backup.Contents) -> String {
        let missing = contents.missing > 0 ? " \(count(contents.missing, "photo file")) aren’t in it." : ""
        return "It has \(count(contents.items, "item")) and \(count(contents.photos, "photo")).\(missing) Magpie closes and opens again, and anything you’re editing isn’t saved. The collection you have now is kept in Magpie’s Backups folder."
    }

    private func backUp() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = Backup.name()
        panel.prompt = "Back Up"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard !FileManager.default.fileExists(atPath: url.path) else {
            status = "There’s already something called \(url.lastPathComponent) there. Choose another name."
            return
        }
        do {
            let csv = try CollectionFile.text(in: context)
            run("Backing up…") {
                try Backup.make(at: url, csv: csv)
                return "Saved \(url.lastPathComponent)."
            }
        } catch {
            status = error.localizedDescription
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = "Choose a Magpie backup"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        isBusy = true
        status = "Looking at the backup…"
        Task {
            do {
                let contents = try await Task.detached { try Backup.check(url) }.value
                status = ""
                chosen = (url, contents)
            } catch {
                status = error.localizedDescription
            }
            isBusy = false
        }
    }

    private func restore(_ url: URL) {
        run("Copying the backup…") {
            try Backup.prepareRestore(of: url)
            await MainActor.run { Relaunch.now() }
            return "Reopening…"
        }
    }

    private func run(_ message: String, _ work: @escaping @Sendable () async throws -> String) {
        isBusy = true
        status = message
        Task {
            do { status = try await Task.detached { try await work() }.value } catch { status = error.localizedDescription }
            isBusy = false
        }
    }
}

func count(_ number: Int, _ thing: String) -> String { "\(number) \(thing)\(number == 1 ? "" : "s")" }

enum Relaunch {
    /// Opens Magpie again once this one has closed, so two never have the same collection open.
    @MainActor static func now() {
        let helper = Process()
        helper.executableURL = URL(filePath: "/bin/sh")
        // The path is an argument and not part of the script, whatever is in it.
        helper.arguments = ["-c", "while /bin/kill -0 \"$1\" 2>/dev/null; do /bin/sleep 0.2; done; p=$2; shift 2; /usr/bin/open \"$p\" --args \"$@\"", "sh",
                            "\(ProcessInfo.processInfo.processIdentifier)", Bundle.main.bundlePath]
        // Another collection, opened for trying things out, is the one that opens again.
        if let folder = Storage.otherFolder { helper.arguments? += ["-CollectionFolder", folder.path] }
        try? helper.run()
        NSApp.terminate(nil)
    }
}
