import CoreGraphics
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

    @Test func anImportBringsPhotoAddressesInOrder() throws {
        let header = "id,brand,name,category,type,price_usd,original_price,original_currency,fx_rate_to_usd,fx_date,price_entered_by,url,image_url,more_image_urls,where_to_buy,found_through,found_through_url,description,notes,date_added"
        let row = "a,,Mug,Home,,,,,,,,,https://shop.example/main.png,https://shop.example/2.png https://shop.example/3.png,US only,,,,,"
        try CollectionFile.add(Catalog.parse(header + "\n" + row).items, to: context)
        let item = try #require(try context.fetch(FetchDescriptor<Item>()).first)
        #expect(item.orderedImages.map(\.sourceURL) == ["main", "2", "3"].map { "https://shop.example/\($0).png" })
        #expect(item.buyIn == .usa)
    }

    // MARK: The wall

    private func photos(_ count: Int) -> [WallLayout.Photo] {
        let shapes = [0.67, 0.8, 1, 1, 0.75, 1.5]
        return (0..<count).map { WallLayout.Photo(file: "photo-\($0).jpg", shape: shapes[$0 % shapes.count]) }
    }

    @Test(arguments: [500.0, 700, 900, 1111, 1280, 1500, 1900, 2560, 3440]) func theWallIsNeat(width: Double) {
        let wall = WallLayout(photos: photos(120), width: width)
        #expect(wall == WallLayout(photos: photos(120), width: width))
        #expect(wall.frames.count == 120 && !wall.frames.contains(.zero))
        // A few large squares, except where there are only two columns.
        let large = wall.frames.count { $0.width > wall.frames.map(\.width).min()! * 1.5 }
        #expect(width < 900 ? large == 0 : (5...10).contains(large))
        for (index, frame) in wall.frames.enumerated() {
            // Never wider than it is tall, whatever the photo's shape.
            #expect(frame.height >= frame.width - 0.01)
            #expect(frame.minX >= 19.9 && frame.maxX <= width - 19.9 && frame.maxY <= wall.height - 19.9)
            #expect(!wall.frames[..<index].contains { $0.insetBy(dx: -9, dy: -9).intersects(frame.insetBy(dx: -9, dy: -9)) })
            // No holes: each tile is at the top, or exactly one gap below the tiles above it.
            let columnsUsed = [frame.minX + 1, frame.maxX - 1]
            #expect(frame.minY < 20.1 || columnsUsed.allSatisfy { x in
                wall.frames.contains { $0.minX < x && $0.maxX > x && abs($0.maxY + 20 - frame.minY) < 0.01 }
            })
        }
    }

    @Test func tallPhotosGetPortraitsAndTheRestSquares() {
        let photos = photos(120)
        for (photo, frame) in zip(photos, WallLayout(photos: photos, width: 1280).frames) {
            let isPortrait = frame.height > frame.width * 1.4 && frame.height < frame.width * 1.6
            #expect(isPortrait == (photo.shape < 0.85))
            #expect(isPortrait || abs(frame.height - frame.width) < 0.01)
        }
    }

    /// Photos of every kind, about two in three of them cutouts.
    private func mixed(_ count: Int, seed: Int) -> [WallLayout.Photo] {
        let shapes = [0.67, 0.8, 1, 1, 0.75, 1.5, 1]
        let products: [UInt32?] = [nil, 0xE6C15A, 0x202020, 0xF4F4F2, 0xC98A7A, 0x2B5DA8, nil, 0x8A8A8C, 0xEDE6D8]
        return (0..<count).map {
            let mix = ($0 &* 7919 &+ seed &* 104_729) % 1009
            return WallLayout.Photo(file: "\(seed)-\($0).png", shape: shapes[mix % 7], isCutout: mix % 3 > 0, product: products[mix % 9].map(ProductColor.init(hex:)))
        }
    }

    @Test(arguments: [500.0, 700, 900, 1111, 1280, 1500, 1900, 2560, 3440]) func neighborsNeverShareAColor(width: Double) {
        for seed in 0..<12 {
            let photos = mixed(150, seed: seed).map { photo in
                // Every other wall is all cutouts, the hardest kind.
                var photo = photo
                photo.isCutout = photo.isCutout || seed % 2 == 0
                return photo
            }
            let wall = WallLayout(photos: photos, width: width)
            #expect(wall == WallLayout(photos: photos, width: width))
            #expect(zip(photos, wall.colors).allSatisfy { $0.isCutout == ($1 != nil) })
            for (index, frame) in wall.frames.enumerated() {
                for other in 0..<index where wall.colors[index].flatMap({ a in wall.colors[other].map(a.clashes) }) == true {
                    let next = wall.frames[other]
                    let isBeside = frame.insetBy(dx: -15, dy: 1).intersects(next.insetBy(dx: -15, dy: 1))
                    let isBelow = frame.insetBy(dx: 1, dy: -15).intersects(next.insetBy(dx: 1, dy: -15))
                    #expect(!isBeside && !isBelow)
                }
            }
            let narrow = wall.frames.map(\.width).min()!
            #expect(zip(wall.frames, wall.colors).allSatisfy { $0.width < narrow * 1.5 || $1.map(TileColor.forLarge.contains) ?? true })
            // About as many of each, as far as the two that can't touch allow, and seldom one that doesn't suit the product.
            let uses = TileColor.allCases.map { color in wall.colors.count { $0 == color } }
            #expect(uses.max()! - uses.min()! <= max(6, uses.max()! * 2 / 5), "\(uses)")
            let same = zip(photos, wall.colors).count { photo, color in
                photo.isCutout && color != nil && photo.product.map { TileColor.closeness(to: $0)[color!, default: 0] > 0.99 } ?? false
            }
            #expect(same <= photos.count / 12, "\(same)")
        }
    }

    @Test func colorsClosestToAProduct() throws {
        func product(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) throws -> CGImage {
            let context = try #require(CGContext(data: nil, width: 200, height: 200, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(CGColor(srgbRed: red, green: green, blue: blue, alpha: 1))
            context.fillEllipse(in: CGRect(x: 40, y: 40, width: 120, height: 120))
            return try #require(context.makeImage())
        }
        let gold = try ProductColor(of: product(0.8, 0.6, 0.2))
        #expect(gold == ProductColor(hex: 0xCC9933) && ProductColor(gold.text) == gold)
        #expect(ProductColor("none") == nil && ProductColor("yellow") == nil)

        // White goes on the third or fourth, then gray. Yellow keeps away from the third, and black can go on any.
        let white = TileColor.closeness(to: ProductColor(hex: 0xF7F7F5))
        #expect(white[.three] == nil && white[.four] == nil && white[.five]! < white[.one]! && white[.one] == white[.two])
        #expect(TileColor.closeness(to: gold) == [.three: 1])
        #expect(TileColor.closeness(to: ProductColor(hex: 0x1A1A1A)).values.allSatisfy { $0 == 0 })
    }

    /// A plain studio photo with a dark product in part of it, measured in hundredths.
    private func studio(_ width: Int, _ height: Int, product: CGRect, background: CGFloat? = 0.96) throws -> CGImage {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        if let background {
            context.setFillColor(gray: background, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        context.setFillColor(gray: 0.2, alpha: 1)
        context.fill(product.applying(CGAffineTransform(scaleX: CGFloat(width) / 100, y: CGFloat(height) / 100)))
        return try #require(context.makeImage())
    }

    @Test func productsAreNeverCutOff() throws {
        // Plain background may go, but not a product that reaches the edge.
        #expect(try PhotoFit.plain(studio(600, 400, product: CGRect(x: 40, y: 30, width: 20, height: 40)), in: 1) == .fills)
        #expect(try PhotoFit.plain(studio(600, 400, product: CGRect(x: 5, y: 30, width: 90, height: 40)), in: 1) == .whole)
        #expect(try PhotoFit.plain(studio(400, 500, product: CGRect(x: 4, y: 20, width: 92, height: 60)), in: 0.65) == .whole)
        #expect(try PhotoFit.plain(studio(400, 400, product: CGRect(x: 0, y: 0, width: 100, height: 60)), in: 1) == .fills)
        // A cutout has room around it.
        #expect(try PhotoFit.plain(studio(600, 300, product: CGRect(x: 10, y: 10, width: 80, height: 80), background: nil), in: 1) == .spaced)
    }

    @Test func fourColumnsAt1280() {
        let wall = WallLayout(photos: photos(120), width: 1280)
        #expect(Set(wall.frames.map { Int($0.width) }) == [295, 610])
        #expect(WallLayout(photos: [], width: 1280).frames.isEmpty && WallLayout(photos: photos(3), width: 0).frames.isEmpty)
    }

    @Test func eachPhotoIsLookedAtOnce() async throws {
        let file = try #require(try files.save(samplePNG()))
        item("Mug", [(file, nil), ("not here.png", nil)])
        try context.save()
        let worker = PhotoWorker()
        worker.files = files
        worker.start(context)
        await worker.finish()
        let images = try context.fetch(FetchDescriptor<ItemImage>(sortBy: [SortDescriptor(\.order)]))
        // The sample is wide and see-through. The missing one waits.
        #expect(images.map(\.shape) == [640.0 / 427, nil] && images.map(\.tileFit) == ["spaced", nil])
        let tile = try #require(await WallTile.all(in: container, files: files).first)
        #expect(tile.fit == .spaced && tile.photo.shape == 640.0 / 427)
    }

    @Test func ownedItemsAreNotOnExplore() async throws {
        let file = try #require(try files.save(samplePNG()))
        for position in 0..<12 {
            let item = Item(position: position, name: "\(position)", category: "Home")
            item.isOwned = position % 4 == 0
            context.insert(item)
            item.images.append(ItemImage(originalFile: file, order: 0))
        }
        try context.save()
        func names(_ seed: UInt64?) async -> [String] { ExploreOrder.sorted(await WallTile.all(in: container, files: files), seed: seed, position: \.position).map(\.label) }
        for seed in [nil, 7] as [UInt64?] {
            let before = await names(seed)
            #expect(Set(before) == ["1", "2", "3", "5", "6", "7", "9", "10", "11"])
            // Buying one takes it off the wall, and the others keep their order.
            let item = try #require(try context.fetch(FetchDescriptor<Item>()).first { $0.name == "6" })
            item.isOwned = true
            try context.save()
            #expect(await names(seed) == before.filter { $0 != "6" })
            item.isOwned = false
            try context.save()
        }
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
