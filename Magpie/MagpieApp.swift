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
                        .task { await startup.fetchPhotos() }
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
        // Test runs start the app too. They don't need its window.
        .defaultLaunchBehavior(Startup.isTesting ? .suppressed : .automatic)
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

    // Tests run inside the app, and must never touch the real collection or contact a shop.
    nonisolated static let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    private var isFetchingPhotos = false

    init() {
        do {
            let container = try Storage.open(inMemory: Self.isTesting)
            self.container = container
            let record = try CatalogImporter.importBundledCatalog(into: container.mainContext)
            try CatalogImporter.addMissingPrices(into: container.mainContext)
            if let record, !record.failures.isEmpty {
                show("\(record.failures.count) rows in the catalog couldn’t be imported:\n\n" + record.failures.joined(separator: "\n"))
            }
        } catch {
            show("Magpie couldn’t open your collection. \(error.localizedDescription)")
        }
    }

    func fetchPhotos() async {
        guard !Self.isTesting, !isFetchingPhotos, let container else { return }
        isFetchingPhotos = true
        // Photos are a nicety. A failure leaves the placeholder, and the rest is tried the next time the app opens.
        try? await PhotoFetcher(context: container.mainContext).run()
        isFetchingPhotos = false
    }

    private func show(_ text: String) {
        message = text
        hasMessage = true
    }
}
