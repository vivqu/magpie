import MagpieCore
import SwiftData
import SwiftUI

@main
struct MagpieApp: App {
    @State private var startup = Startup()

    var body: some Scene {
        Window("Magpie", id: "main") {
            ZStack {
                if let container = startup.container {
                    MainWindow(progress: startup.opened)
                        .modelContainer(container)
                        .accessibilityHidden(!startup.isReady)
                        .toolbarVisibility(startup.isReady ? .automatic : .hidden, for: .windowToolbar)
                        .task { await startup.fetchPhotos() }
                        .task { await startup.convertPrices() }
                        // New photos, however they got here.
                        .onChange(of: startup.isReady) { startup.lookAtPhotos() }
                        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in startup.lookAtPhotos() }
                        .onChange(of: ImageCache.arrivals.count) { startup.lookAtPhotos() }
                        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                            Task { await startup.convertPrices() }
                        }
                }
                if !startup.isReady { LoadingScreen(progress: startup.progress, appeared: startup.loadingAppeared) }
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
        .defaultLaunchBehavior(Startup.isTesting || Startup.isTrial ? .suppressed : .automatic)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            ShuffleCommand()
            FindCommand()
        }

        Settings { SettingsWindow(container: startup.container) }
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
    #if DEBUG
    /// `-DontCut <catalog ids>` keeps the background of main photos whose cutouts came out badly.
    static var uncut: String? { UserDefaults.standard.string(forKey: "DontCut") }
    /// `-FixPrices <id:wrong:right,…>` corrects US dollar prices read wrongly, where the wrong one is still there.
    static var priceFixes: String? { UserDefaults.standard.string(forKey: "FixPrices") }
    static var isTrial: Bool { LinkTrial.links != nil || USACheck.results != nil || USACheck.chosen != nil || LinkPass.isAsked || uncut != nil || priceFixes != nil || SpeedTest.itemsToMake > 0 }
    #else
    static let isTrial = false
    #endif
    private var isFetchingPhotos = false

    /// How much of the collection is ready to show, from 0 to 1.
    private(set) var progress = 0.0
    private(set) var isReady = false

    /// The loading screen stays at least this long, counted from when it appears. Tests and measurements don't wait.
    #if DEBUG
    @ObservationIgnored var loadingTime: Duration = isTesting || SpeedTest.results != nil ? .zero : LoadingScreen.time
    #else
    @ObservationIgnored var loadingTime = LoadingScreen.time
    #endif
    @ObservationIgnored private var loadingStart: ContinuousClock.Instant?
    @ObservationIgnored private var isLoaded = false

    func loadingAppeared() { loadingStart = loadingStart ?? .now }

    @ObservationIgnored private(set) var opening: Task<Void, Never>?

    init() { opening = Task { await open() } }

    /// Storage opens away from the main thread, so the window can show something meanwhile.
    private func open() async {
        do {
            let container = try await Task.detached { try Storage.open(inMemory: Self.isTesting) }.value
            #if DEBUG
            if try startTrial(in: container) { return }
            #endif
            if Storage.otherFolder == nil {
                let record = try CatalogImporter.importBundledCatalog(into: container.mainContext)
                try CatalogImporter.addMissingPrices(into: container.mainContext)
                if let record, !record.failures.isEmpty {
                    show("\(record.failures.count) rows in the catalog couldn’t be imported:\n\n" + record.failures.joined(separator: "\n"))
                }
            }
            progress = 0.2
            self.container = container
        } catch {
            isReady = true
            show("Magpie couldn’t open your collection. \(error.localizedDescription)")
        }
    }

    #if DEBUG
    /// The jobs started from the command line, which show no window.
    private func startTrial(in container: ModelContainer) throws -> Bool {
        if let links = LinkTrial.links {
            Task { await LinkTrial.run(links, in: container.mainContext) }
        } else if let file = USACheck.results {
            Task { await USACheck.run(file, in: container.mainContext) }
        } else if LinkPass.isAsked {
            Task {
                await LinkPass.run(in: container.mainContext)
                NSApp.terminate(nil)
            }
        } else if let ids = Startup.uncut {
            print("Left alone \(try PhotoWorker.leaveAlone(Set(ids.split(separator: ",").map(String.init)), in: container.mainContext))")
            Task { NSApp.terminate(nil) }
        } else if let fixes = Startup.priceFixes {
            print("Corrected \(try fixPrices(fixes, in: container.mainContext))")
            Task { NSApp.terminate(nil) }
        } else if let file = USACheck.chosen {
            let ids = try String(contentsOfFile: file, encoding: .utf8).split(whereSeparator: \.isNewline).map(String.init)
            print("Tagged \(try USACheck.tag(Set(ids), in: container.mainContext))")
            Task { NSApp.terminate(nil) }
        } else if SpeedTest.itemsToMake > 0 {
            Task {
                do { try await SpeedTest.makeItems(SpeedTest.itemsToMake, in: container.mainContext) } catch { print(error) }
                NSApp.terminate(nil)
            }
        } else {
            return false
        }
        return true
    }

    private func fixPrices(_ fixes: String, in context: ModelContext) throws -> [String] {
        let items = try context.fetch(FetchDescriptor<Item>())
        var fixed: [String] = []
        for fix in fixes.split(separator: ",") {
            let parts = fix.split(separator: ":").map(String.init)
            guard parts.count == 3, let wrong = Decimal(string: parts[1]), let right = Decimal(string: parts[2]),
                  let item = items.first(where: { $0.catalogID == parts[0] }), let price = item.price,
                  price.originalCurrency == "USD", price.originalAmount == wrong, !price.isEnteredByHand else { continue }
            price.originalAmount = right
            price.usd = right
            fixed.append(item.name)
        }
        try context.save()
        return fixed
    }
    #endif

    /// Told by the first screen as it loads. The loading screen goes once it's done and has been up long enough.
    func opened(_ part: Double) {
        guard !isReady, !isLoaded else { return }
        progress = 0.2 + part * 0.8
        guard part >= 1 else { return }
        isLoaded = true
        #if DEBUG
        // Keeps the loading screen up for a look at it, going round and round.
        if UserDefaults.standard.bool(forKey: "HoldLoading") {
            Task {
                while true {
                    progress = progress >= 1.4 ? 0 : progress + 0.1
                    try? await Task.sleep(for: .milliseconds(250))
                }
            }
            return
        }
        SpeedTest.ready(at: SpeedTest.sinceLaunch)
        #endif
        let end = (loadingStart ?? .now) + loadingTime
        guard end > .now else { return isReady = true }
        Task {
            try? await Task.sleep(until: end)
            isReady = true
        }
    }

    func fetchPhotos() async {
        guard !Self.isTesting, !isFetchingPhotos, let container else { return }
        isFetchingPhotos = true
        // Photos are a nicety. A failure leaves the placeholder, and the rest is tried the next time the app opens.
        try? await PhotoFetcher(context: container.mainContext).run()
        isFetchingPhotos = false
    }

    func lookAtPhotos() {
        guard !Self.isTesting, isReady, let container else { return }
        PhotoWorker.shared.start(container.mainContext)
    }

    /// Runs whenever the app comes forward. It does nothing unless a price is waiting.
    func convertPrices() async {
        guard !Self.isTesting, let container else { return }
        try? await PriceConverter.run(in: container.mainContext, rate: ShopReader.live.rate)
    }

    private func show(_ text: String) {
        message = text
        hasMessage = true
    }
}
