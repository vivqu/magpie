import Foundation
import MagpieCore
import SwiftData
import Testing
@testable import Magpie

@MainActor @Suite struct PhotoTests {
    let folder: TemporaryFolder
    let container: ModelContainer
    var context: ModelContext { container.mainContext }
    var files: ImageFiles { ImageFiles(folder: folder.url) }

    init() throws {
        folder = try TemporaryFolder()
        container = try Storage.open(inMemory: true)
    }

    private func item(_ name: String, _ photos: [(file: String, address: String?)]) {
        let item = Item(position: 0, name: name, category: "")
        context.insert(item)
        for (order, photo) in photos.enumerated() {
            item.images.append(ItemImage(originalFile: photo.file, sourceURL: photo.address, order: order, isUploaded: photo.address == nil))
        }
    }

    @Test func onlyMissingPhotosAreDownloaded() async throws {
        let here = try #require(try files.save(samplePNG()))
        let before = try Data(contentsOf: files.original(here))
        item("Mug", [(here, "https://shop.example/here.png"), ("gone.png", "https://shop.example/gone.png")])
        item("Lamp", [("dead.png", "https://shop.example/dead.png"), ("mine.png", nil)])
        try context.save()

        let photos = MissingPhotos()
        (photos.files, photos.pause) = (files, .zero)
        photos.image = { url in
            #expect(url.lastPathComponent != "here.png")
            return url.lastPathComponent == "gone.png" ? samplePNG() : Data("not an image".utf8)
        }
        photos.check(context)
        #expect(photos.count == .init(missing: 2, backupOnly: 1))
        photos.start(context)
        await photos.finish()
        #expect(files.exists("gone.png") && !files.exists("dead.png") && photos.failed == ["Lamp"])
        #expect(try Data(contentsOf: files.original(here)) == before)
        #expect(FileManager.default.fileExists(atPath: files.small("gone.png").path))
    }

    @Test func stoppingAndStartingAgainCarriesOn() async throws {
        item("Mug", (0..<3).map { ("\($0).png", "https://shop.example/\($0).png") })
        try context.save()
        let photos = MissingPhotos()
        (photos.files, photos.pause) = (files, .zero)
        photos.image = { url in
            if url.lastPathComponent == "1.png" { await MainActor.run { photos.stop() } }
            return samplePNG()
        }
        photos.start(context)
        await photos.finish()
        #expect(files.exists("0.png") && !files.exists("2.png"))
        photos.image = { _ in samplePNG() }
        photos.start(context)
        await photos.finish()
        #expect(photos.total == 2 && files.exists("1.png") && files.exists("2.png") && photos.failed.isEmpty)
    }

    @Test func theCatalogBringsPhotoAddressesInOrder() throws {
        let header = "id,brand,name,category,type,price_usd,original_price,original_currency,fx_rate_to_usd,fx_date,price_entered_by,url,image_url,more_image_urls,where_to_buy,found_through,found_through_url,description,notes,date_added"
        let row = "a,,Mug,Home,,,,,,,,,https://shop.example/main.png,https://shop.example/2.png https://shop.example/3.png,US only,,,,,"
        try CatalogImporter.importOnce(header + "\n" + row, into: context)
        let item = try #require(try context.fetch(FetchDescriptor<Item>()).first)
        #expect(item.orderedImages.map(\.sourceURL) == ["main", "2", "3"].map { "https://shop.example/\($0).png" })
        #expect(item.buyIn == .usa)
    }

    // MARK: The wall

    private func photos(_ count: Int) -> [WallLayout.Photo] {
        let shapes = [0.67, 0.8, 1, 1, 0.75, 1.5]
        return (0..<count).map { WallLayout.Photo(file: "photo-\($0).jpg", shape: shapes[$0 % shapes.count]) }
    }

    @Test(arguments: [700.0, 900, 1280, 1900]) func theWallIsNeat(width: Double) {
        let wall = WallLayout(photos: photos(120), width: width)
        #expect(wall == WallLayout(photos: photos(120), width: width))
        #expect(wall.frames.count == 120 && !wall.frames.contains(.zero))
        for (index, frame) in wall.frames.enumerated() {
            #expect(frame.minX >= 19.9 && frame.maxX <= width - 19.9 && frame.maxY <= wall.height - 19.9)
            #expect(!wall.frames[..<index].contains { $0.insetBy(dx: -9, dy: -9).intersects(frame.insetBy(dx: -9, dy: -9)) })
            // Little is ever cut off.
            #expect((0.8...1.25).contains(frame.width / frame.height / photos(120)[index].shape))
        }
    }

    @Test func fourColumnsAt1280() {
        let wall = WallLayout(photos: photos(120), width: 1280)
        #expect(Set(wall.frames.map { Int($0.width) }) == [295, 610])
        #expect(WallLayout(photos: [], width: 1280).frames.isEmpty && WallLayout(photos: photos(3), width: 0).frames.isEmpty)
    }

    @Test func itemsWithoutAPhotoAreLeftOut() async throws {
        let file = try #require(try files.save(samplePNG()))
        item("Mug", [(file, nil)])
        item("Lamp", [])
        item("Chair", [("not here.png", nil)])
        try context.save()
        let tiles = await WallTile.all(in: container, files: files)
        #expect(tiles.map(\.label) == ["Mug"])
    }
}
