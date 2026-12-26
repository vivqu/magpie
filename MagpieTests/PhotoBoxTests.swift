import CoreGraphics
import Foundation
import Testing
@testable import Magpie

@MainActor @Suite struct PhotoBoxTests {
    private let box = CGSize(width: 640, height: 200)

    private func photo(_ width: Int, _ height: Int) throws -> CGImage {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        return try #require(context.makeImage())
    }

    @Test(arguments: [(600, 600), (300, 1200), (1600, 300), (40, 40)])
    func `A dropped photo is whole and centered in the box`(width: Int, height: Int) throws {
        let place = PhotoBox.place(for: try photo(width, height), in: box)
        #expect(abs(place.width / place.height - CGFloat(width) / CGFloat(height)) < 0.01)
        #expect(place.height <= box.height * 0.77 + 0.01 && place.width <= box.width / 2 + 0.01)
        #expect(abs(place.midX - 320) < 0.01 && abs(place.midY - 100) < 0.01)
    }

    @Test func `Files that aren't photos have no preview`() async {
        #expect(await PhotoBox.preview([Data(), Data("not a photo".utf8)]) == nil)
    }
}
