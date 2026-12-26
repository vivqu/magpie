import Foundation

/// Notes in the app's preferences whether anything is open that quitting would lose, so that can be checked from outside
/// before Magpie is replaced with a newer build. It says only which kind, never what's in it.
@MainActor enum OpenWork: String {
    case form, addPage, settings

    private static let key = "OpenWork"
    private static var open: Set<OpenWork> = []

    func set(_ isOpen: Bool) {
        if isOpen { Self.open.insert(self) } else { Self.open.remove(self) }
        if !Startup.isTesting { UserDefaults.standard.set(Self.summary, forKey: Self.key) }
    }

    static var summary: String { open.isEmpty ? "nothing" : open.map(\.rawValue).sorted().joined(separator: " ") }
}
