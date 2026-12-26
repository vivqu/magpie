import AppKit
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Magpie

/// Checks what a copied photo leaves on a pasteboard of its own. The Mac's clipboard is never touched.
@MainActor @Suite struct CopyTests {
    let folder: TemporaryFolder
    let pasteboard = NSPasteboard.withUniqueName()
    var files: ImageFiles { ImageFiles(folder: folder.url.appending(path: "Images")) }
    var copier: PhotoCopier { PhotoCopier(files: files, pasteboard: pasteboard, folder: folder.url.appending(path: "Copied")) }

    init() throws { folder = try TemporaryFolder() }

    /// Clear on the left, red on the right.
    private func picture(_ type: UTType, width: Int = 1500, height: Int = 900, turned: Bool = false) throws -> Data {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: width / 2, y: 0, width: width / 2, height: height))
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), turned ? [kCGImagePropertyOrientation: 6] as CFDictionary : nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    private func pasted() throws -> (file: URL, picture: NSBitmapImageRep) {
        let file = try #require((pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first)
        let png = try #require(pasteboard.data(forType: .png))
        #expect(NSImage(pasteboard: pasteboard) != nil && pasteboard.pasteboardItems?.count == 1)
        return (file, try #require(NSBitmapImageRep(data: png)))
    }

    @Test func aJPEGIsCopiedFullSizeAndUnchanged() async throws {
        let before = NSPasteboard.general.changeCount
        let data = try picture(.jpeg)
        let name = try #require(try files.save(data))
        #expect(await copier.copy(name, name: "Mix & Match boots"))
        let (file, picture) = try pasted()
        #expect(file.lastPathComponent == "Mix & Match boots.jpg")
        #expect(try Data(contentsOf: file) == data)
        #expect(pasteboard.data(forType: .init("public.jpeg")) == data)
        #expect(picture.pixelsWide == 1500 && picture.pixelsHigh == 900)
        #expect(NSPasteboard.general.changeCount == before)
    }

    @Test(arguments: [UTType.png, .heic]) func aClearBackgroundStaysClear(type: UTType) async throws {
        let name = try #require(try files.save(try picture(type)))
        #expect(await copier.copy(name, name: "Lamp"))
        let (file, picture) = try pasted()
        #expect(file.lastPathComponent == "Lamp.png")
        let saved = try #require(NSBitmapImageRep(data: Data(contentsOf: file)))
        for image in [picture, saved] {
            #expect(image.pixelsWide == 1500)
            #expect(image.colorAt(x: 100, y: 400)?.alphaComponent == 0 && image.colorAt(x: 1400, y: 400)?.alphaComponent == 1)
        }
    }

    @Test func aSidewaysPhotoIsTurnedUpright() async throws {
        let name = try #require(try files.save(try picture(.jpeg, turned: true)))
        #expect(await copier.copy(name, name: "Mug"))
        let picture = try pasted().picture
        #expect(picture.pixelsWide == 900 && picture.pixelsHigh == 1500)
    }

    @Test func onlyTheLatestFileIsKeptAndNamesAreSafe() async throws {
        let name = try #require(try files.save(try picture(.png)))
        #expect(await copier.copy(name, name: "First"))
        let first = try pasted().file
        #expect(await copier.copy(name, name: "../50/50: a"))
        let second = try pasted().file
        #expect(second.lastPathComponent == "-50-50- a.png" && FileManager.default.fileExists(atPath: second.path))
        #expect(!FileManager.default.fileExists(atPath: first.path))
    }

    @Test func aMissingPhotoLeavesTheClipboardAlone() async throws {
        pasteboard.setString("kept", forType: .string)
        #expect(await copier.copy("gone.jpg", name: "Mug") == false)
        #expect(pasteboard.string(forType: .string) == "kept")
    }
}
