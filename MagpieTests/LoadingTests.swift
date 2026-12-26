import CoreGraphics
import Foundation
import MagpieCore
import SwiftUI
import Testing
@testable import Magpie

@MainActor @Suite struct LoadingTests {
    private func entries(_ names: String...) -> [LoadingPhotos.Entry] { names.map { .init(file: $0, isSpaced: $0.hasPrefix("s")) } }
    nonisolated private static func image() -> CGImage {
        let context = CGContext(data: nil, width: 40, height: 40, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
        return context.makeImage()!
    }

    @Test func aTileNeverShowsBeforeItsPhoto() async throws {
        let photos = LoadingTiles()
        func shown() -> [Bool] { (0..<6).map { photos.isShown($0, progress: 1, reduceMotion: false) } }
        #expect(!shown().contains(true) && !photos.isShown(0, progress: 1, reduceMotion: true))
        // The second photo isn't read until it's let go.
        let (gate, letGo) = AsyncStream.makeStream(of: Void.self)
        let reading = Task {
            await photos.read(entries("a", "slow", "c")) { name in
                if name == "slow" { for await _ in gate {} }
                return Self.image()
            }
        }
        while photos.tiles.isEmpty { try await Task.sleep(for: .milliseconds(2)) }
        #expect(shown() == [true, false, false, false, false, false])
        letGo.finish()
        await reading.value
        #expect(shown() == [true, true, true, false, false, false])
        // Its turn still counts.
        #expect((0..<6).map { photos.isShown($0, progress: 0.2, reduceMotion: false) } == [true, true, false, false, false, false])
    }

    @Test func othersStandInForPhotosThatAreGone() async {
        let photos = LoadingTiles()
        await photos.read(entries("gone1", "a", "s1", "gone2", "b", "c", "d", "s2", "e", "f")) { $0.hasPrefix("gone") ? nil : Self.image() }
        #expect(photos.tiles.map(\.isSpaced) == [false, true, false, false, false, true])
        let none = LoadingTiles()
        await none.read(entries("gone1", "gone2")) { _ in nil }
        #expect(none.tiles.isEmpty && !none.isShown(0, progress: 1, reduceMotion: true))
    }

    /// The screens under test write this list too. In the real folder, that would leave the next opening without photos.
    @Test func testsKeepAwayFromTheRealCollection() {
        let real = Storage.realFolder.standardizedFileURL.path
        for url in [Storage.folder, LoadingPhotos.file, ImageFiles.shared.folder] { #expect(!url.standardizedFileURL.path.hasPrefix(real)) }
    }

    /// An unreadable list is the same as none.
    @Test func theListIsReadBackAndAnOldOneIsLeftOut() throws {
        let folder = try TemporaryFolder()
        let file = folder.url.appending(path: "Loading photos.json")
        #expect(LoadingPhotos.saved(in: file).isEmpty)
        try Data(#"["a.png","b.png"]"#.utf8).write(to: file)
        #expect(LoadingPhotos.saved(in: file).isEmpty)
        try JSONEncoder().encode(entries("a", "s")).write(to: file)
        #expect(LoadingPhotos.saved(in: file) == entries("a", "s"))
    }

    /// With no photos to show, only the magpie is there.
    @Test func noEmptyBoxesAreDrawn() async throws {
        let folder = try TemporaryFolder()
        let view = NSHostingView(rootView: LoadingScreen(progress: 1, list: folder.url.appending(path: "none.json")))
        view.frame = NSRect(x: 0, y: 0, width: 800, height: 600)
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        try await Task.sleep(for: .milliseconds(2800))
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let scale = bitmap.pixelsWide / 800
        // Where the first tile would be, against the paper in the corner.
        #expect(bitmap.colorAt(x: 340 * scale, y: 150 * scale) == bitmap.colorAt(x: 5 * scale, y: 5 * scale))
    }
}
