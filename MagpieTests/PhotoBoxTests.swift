import CoreGraphics
import Foundation
import Testing
@testable import Magpie

@MainActor @Suite struct PhotoBoxTests {
    private let box = CGSize(width: 640, height: 200)
    private let shapes: [CGFloat] = [1, 0.25, 1.5, 0.66, 5, 1, 1, 0.1, 2, 1, 1, 1]

    @Test(arguments: 1...12, [640.0, 520.0]) func `Photos share one centered row, whole and apart`(count: Int, width: Double) {
        let box = CGSize(width: width, height: 200)
        let places = FindPlaces(shapes: Array(shapes.prefix(count)), in: box)
        #expect(places.photos.count == min(count, 5) && (places.more != nil) == (count > 5))
        let row = places.photos + [places.more].compactMap { $0 }
        for (index, frame) in row.enumerated() {
            #expect(CGRect(origin: .zero, size: box).contains(frame))
            if index > 0 { #expect(frame.minX >= row[index - 1].maxX + FindPlaces.gap - 0.01) }
            #expect(frame.maxY <= places.hint.minY && abs(frame.midY - row[0].midY) < 0.01)
        }
        for (frame, shape) in zip(places.photos, shapes) { #expect(abs(frame.width / frame.height - shape) < 0.01 * shape) }
        #expect(places.hint.maxY <= box.height)
    }

    @Test func `One photo is large, and four or more have a square each`() {
        #expect(abs(FindPlaces(shapes: [1], in: box).photos[0].height - 154) < 0.01)
        let six = FindPlaces(shapes: Array(repeating: 1, count: 6), in: box)
        #expect(six.photos.allSatisfy { $0.size == CGSize(width: 96, height: 96) })
        #expect(abs(six.photos[0].minX - (box.width - six.more!.maxX)) < 0.01)
        #expect(six.nearest(to: 0) == 0 && six.nearest(to: six.photos[2].midX + 5) == 2 && six.nearest(to: 640) == 4)
    }

    @Test func `Photos go at the end in the order they were dropped`() async {
        let find = NewFind()
        #expect(!find.canContinue)
        // The first drop takes longer to arrive than the second.
        let first = find.add {
            try? await Task.sleep(for: .milliseconds(80))
            return [samplePNG(width: 100, height: 100), samplePNG(width: 200, height: 100)]
        }
        let second = find.add { [samplePNG(width: 300, height: 100)] }
        find.link = "shop.example"
        #expect(!find.canContinue)
        await first.value
        await second.value
        #expect(find.photos.map(\.shape) == [1, 2, 3] && find.canContinue && find.message.isEmpty)
        find.move(find.photos[2], to: 0)
        #expect(find.photos.map(\.shape) == [3, 1, 2])
        find.remove(find.photos[1])
        find.link = " "
        #expect(find.photos.map(\.shape) == [3, 2] && find.canContinue && find.hasNoLink)
        find.clear()
        #expect(find.photos.isEmpty && find.link.isEmpty && !find.canContinue)
    }

    @Test func `A file that can't be read is mentioned, and the others stay`() async {
        let find = NewFind()
        await find.add { [samplePNG(), Data("not a photo".utf8)] }.value
        #expect(find.photos.count == 1 && find.message == "One of those files isn’t an image Magpie can read.")
        await find.add { [Data()] }.value
        #expect(find.photos.count == 1 && find.message == "That file isn’t an image Magpie can read.")
        find.link = "x"
        #expect(find.message.isEmpty)
    }
}
