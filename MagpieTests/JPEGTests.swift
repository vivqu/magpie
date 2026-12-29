import CoreGraphics
import Foundation
import ImageIO
import MagpieCore
import SwiftData
import Testing
import UniformTypeIdentifiers
@testable import Magpie

/// Photos with a background become JPEG files when they're kept and that's smaller. The pictures are made up.
@MainActor @Suite struct JPEGTests {
    let folder: TemporaryFolder
    let container: ModelContainer
    var files: ImageFiles { ImageFiles(folder: folder.url) }

    init() throws {
        folder = try TemporaryFolder()
        container = try Storage.open(inMemory: true)
    }

    /// Noise over a gradient, like a photo. It always has an alpha channel, and one pixel can be a little see-through.
    private func picture(width: Int = 700, height: Int = 500, alpha: UInt8 = 255, as type: UTType = .png, properties: [CFString: Any] = [:]) throws -> Data {
        var seed: UInt32 = 1
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                seed = seed &* 1_664_525 &+ 1_013_904_223
                let noise = Int(seed >> 24) % 23
                let at = (y * width + x) * 4
                (pixels[at], pixels[at + 1], pixels[at + 2]) = (UInt8(x * 200 / width + noise), UInt8(y * 200 / height + noise), UInt8(100 + noise))
            }
        }
        let last = pixels.count - 4
        for part in 0..<3 { pixels[last + part] = min(pixels[last + part], alpha) }
        pixels[last + 3] = alpha
        let space = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        let image = try #require(pixels.withUnsafeMutableBytes {
            CGContext(data: $0.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        })
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    private func info(_ url: URL) throws -> (type: String?, properties: [CFString: Any]) {
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        return (CGImageSourceGetType(source) as String?, try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]))
    }

    @Test func aPhotoWithABackgroundBecomesAJPEG() throws {
        let data = try picture(properties: [kCGImagePropertyOrientation: 6])
        let first = try #require(try files.save(data))
        #expect(try Data(contentsOf: files.original(first)) == data)
        let name = try #require(try files.convert(first))
        #expect(name.hasSuffix(".jpeg"))
        let (type, properties) = try info(files.original(name))
        #expect(type == UTType.jpeg.identifier)
        #expect(try Data(contentsOf: files.original(name)).count < data.count)
        // The same size, colors and way up.
        #expect(properties[kCGImagePropertyPixelWidth] as? Int == 700 && properties[kCGImagePropertyPixelHeight] as? Int == 500)
        #expect(properties[kCGImagePropertyProfileName] as? String == "Display P3" && properties[kCGImagePropertyOrientation] as? Int == 6)
        #expect(try info(files.small(name)).type == UTType.jpeg.identifier)
        #expect(files.load(name, small: false)?.width == 500 && files.load(name, small: true) != nil)
        // A copy keeps the kind.
        #expect(try files.copy(name, toOriginals: true).hasSuffix(".jpeg"))
    }

    /// Even one pixel that's hardly see-through is enough.
    @Test(arguments: [0, 254] as [UInt8]) func aSeeThroughPhotoStaysAsItCame(alpha: UInt8) throws {
        let data = try picture(alpha: alpha)
        let name = try #require(try files.save(data))
        #expect(try files.convert(name) == nil && files.convert([name]).isEmpty)
        #expect(try Data(contentsOf: files.original(name)) == data)
    }

    @Test func aPhotoThatWouldGrowStaysAsItCame() throws {
        // One flat color is smaller as PNG, and a JPEG is never made again.
        for data in [samplePNG(width: 300, height: 300), try picture(as: .jpeg, properties: [kCGImageDestinationLossyCompressionQuality: 1])] {
            let name = try #require(try files.save(data))
            #expect(try files.convert(name) == nil && Data(contentsOf: files.original(name)) == data)
        }
    }

    @Test func aPictureThatMovesStaysAsItCame() throws {
        let frame = try #require(CGImageSourceCreateWithData(try picture() as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.gif.identifier as CFString, 2, nil))
        for _ in 0..<2 { CGImageDestinationAddImage(destination, frame, nil) }
        #expect(CGImageDestinationFinalize(destination))
        let name = try #require(try files.save(data as Data))
        #expect(try files.convert(name) == nil)
    }

    /// Download missing photos puts back what the shop sends, under the name the collection has.
    @Test func aPhotoPutBackIsConvertedToo() throws {
        let data = try picture()
        // An import has names without a kind.
        for name in ["one.jpeg", "two"] {
            #expect(try files.restore(data, as: name))
            #expect(try info(files.original(name)).type == UTType.jpeg.identifier && files.load(name, small: true) != nil)
        }
        #expect(try files.restore(data, as: "three.png"))
        #expect(try Data(contentsOf: files.original("three.png")) == data)
    }

    // MARK: Only the photos that are kept

    private func reader(_ data: Data, keep: [Int]) -> ShopReader {
        ShopReader(page: { url in
            WebFetcher.Page(status: 200, finalURL: url.absoluteString, html: """
                <script type="application/ld+json">{"@type":"Product","name":"Towel","image":["https://shop.example/a.png","https://shop.example/b.png","https://shop.example/c.png"]}</script>
                """)
        }, image: { _ in data }, rate: { _ in nil }, ask: { _ in nil }, choose: { _, _ in .success(Maggie.PhotoChoice(keep: keep)) })
    }

    private func names() throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: folder.url.path)).subtracting(["Small"])
    }

    @Test func onlyKeptPhotosAreConverted() async throws {
        let context = container.mainContext
        let data = try picture()
        let draft = ItemDraft(newIn: context, link: "https://shop.example/towel", files: files)
        draft.startReading(with: reader(data, keep: [2, 0]))
        await draft.finishReading()
        // Until it's saved, all three are as they came.
        #expect(try names().count == 3 && names().allSatisfy { $0.hasSuffix(".png") })
        #expect(draft.save())
        let photos = try #require(draft.item).orderedImages
        #expect(photos.map(\.sourceURL) == ["https://shop.example/c.png", "https://shop.example/a.png"])
        #expect(photos.allSatisfy { $0.originalFile.hasSuffix(".jpeg") })
        // The one left out is gone, and so are the PNG files.
        #expect(try names() == Set(photos.map(\.originalFile)))
        #expect(try Set(FileManager.default.contentsOfDirectory(atPath: folder.url.appending(path: "Small").path)) == names())

        // Cancelling leaves nothing.
        let cancelled = ItemDraft(newIn: context, link: "https://shop.example/other", files: files)
        cancelled.startReading(with: reader(data, keep: [0]))
        await cancelled.finishReading()
        cancelled.discard()
        #expect(try names() == Set(photos.map(\.originalFile)))
    }

    /// What a photo was before the sparkle is kept as it came, and the picture without a background stays a PNG.
    @Test func theSparkleKeepsWhatItMadeAndWhatWasThere() async throws {
        let context = container.mainContext
        let (data, clear) = (try picture(), try picture(alpha: 0))
        let draft = ItemDraft(newIn: context, files: files)
        draft.fields.name = "Towel"
        await draft.add([.init(data: clear, original: data)])
        #expect(draft.save())
        let photo = try #require(draft.item?.orderedImages.first)
        #expect(try Data(contentsOf: files.original(photo.originalFile)) == clear)
        #expect(try Data(contentsOf: files.original(#require(photo.keptFile))) == data)
    }

    @Test func anImportConvertsOnlyWhatItKeeps() async throws {
        let item = Item(catalogID: "x", position: 0, name: "Towel", category: "Home", url: "https://shop.example/towel")
        container.mainContext.insert(item)
        try container.mainContext.save()
        let shop = reader(try picture(), keep: [1])
        var fetcher = PhotoFetcher(context: container.mainContext)
        (fetcher.files, fetcher.pause, fetcher.pauseForSameShop) = (files, .zero, .zero)
        (fetcher.page, fetcher.image, fetcher.choose) = (shop.page, shop.image, shop.choose)
        try await fetcher.run()
        #expect(item.images.map(\.sourceURL) == ["https://shop.example/b.png"] && item.images[0].originalFile.hasSuffix(".jpeg"))
        #expect(try names() == [item.images[0].originalFile])
    }
}
