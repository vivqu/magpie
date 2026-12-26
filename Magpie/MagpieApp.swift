import MagpieCore
import SwiftData
import SwiftUI

@main
struct MagpieApp: App {
    @State private var startup = Startup()

    var body: some Scene {
        Window("Magpie", id: "main") {
            Group {
                if let container = startup.container {
                    MainWindow().modelContainer(container)
                } else {
                    Theme.Colors.paper
                }
            }
            .frame(minWidth: Theme.Size.minimumWindow.width, minHeight: Theme.Size.minimumWindow.height)
            .alert("Something needs a look", isPresented: $startup.hasMessage) {
                Button("OK") {}
            } message: {
                Text(startup.message)
            }
        }
        .defaultSize(Theme.Size.window)
        .windowToolbarStyle(.unified(showsTitle: false))

        Settings { SettingsWindow() }
    }
}

/// Opens storage and runs the one-time import.
@MainActor @Observable
final class Startup {
    private(set) var container: ModelContainer?
    private(set) var message = ""
    var hasMessage = false

    init() {
        // Tests run inside the app, and must never touch the real collection.
        let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        do {
            let container = try Storage.open(inMemory: isTesting)
            self.container = container
            let record = try CatalogImporter.importBundledCatalog(into: container.mainContext)
            if let record, !record.failures.isEmpty {
                show("\(record.failures.count) rows in the catalog couldn’t be imported:\n\n" + record.failures.joined(separator: "\n"))
            }
        } catch {
            show("Magpie couldn’t open your collection. \(error.localizedDescription)")
        }
    }

    private func show(_ text: String) {
        message = text
        hasMessage = true
    }
}
