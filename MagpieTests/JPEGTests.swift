import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Magpie

/// New photos with a background become JPEG files when that's smaller. The pictures are made up.
@Suite struct JPEGTests {
    let folder: TemporaryFolder
    var files: ImageFiles { ImageFiles(folder: folder.url) }

    init() throws { folder = try TemporaryFolder() }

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
        let name = try #require(try files.save(data))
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
        #expect(name.hasSuffix(".png"))
        #expect(try Data(contentsOf: files.original(name)) == data)
    }

    @Test func aPhotoThatWouldGrowStaysAsItCame() throws {
        // One flat color is smaller as PNG.
        let flat = samplePNG(width: 300, height: 300)
        #expect(try #require(try files.save(flat)).hasSuffix(".png"))
        let jpeg = try picture(as: .jpeg, properties: [kCGImageDestinationLossyCompressionQuality: 1])
        let name = try #require(try files.save(jpeg))
        #expect(try Data(contentsOf: files.original(name)) == jpeg)
    }

    /// Download missing photos puts back what the shop sends, under the name the collection has.
    @Test func aPhotoPutBackKeepsItsName() throws {
        let data = try picture()
        let name = try #require(try files.save(data))
        files.delete(name)
        #expect(try files.restore(data, as: name))
        #expect(files.load(name, small: true) != nil && files.load(name, small: false)?.width == 700)
    }
}
