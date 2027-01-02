import AppKit
import ImageIO
import MagpieCore
import SwiftData
import Synchronization
import Testing
import UniformTypeIdentifiers
@testable import Magpie

/// Removing and bringing back backgrounds, with a stand-in for OpenAI.
@MainActor @Suite struct BackgroundTests {
    let folder: TemporaryFolder
    var files: ImageFiles { ImageFiles(folder: folder.url.appending(path: "Images")) }

    init() throws { folder = try TemporaryFolder() }

    /// A solid square on a plain background, or on nothing.
    nonisolated static func picture(_ width: Int = 600, _ height: Int = 400, isClear: Bool = false, properties: [CFString: Any] = [:]) -> Data {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        if !isClear {
            context.setFillColor(CGColor(gray: 0.9, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        context.setFillColor(CGColor(srgbRed: 0.6, green: 0.1, blue: 0.1, alpha: 1))
        context.fill(CGRect(x: width / 4, y: height / 4, width: width / 2, height: height / 2))
        let data = NSMutableData()
        let type = isClear ? UTType.png : .jpeg
        let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, properties as CFDictionary)
        CGImageDestinationFinalize(destination)
        return data as Data
    }

    private let works = PhotoCleaner { _ in .success(picture(isClear: true)) }

    private func savedItem() async throws -> Item {
        let container = try Storage.open(in: folder.url)
        folder.containers.append(container)
        let item = Item(position: 0, name: "Bag", category: "Clothes")
        container.mainContext.insert(item)
        let draft = ItemDraft(item, files: files)
        await draft.add([Self.picture(), Self.picture(500, 500)])
        #expect(draft.save())
        return item
    }

    private func names(_ item: Item) -> [String] { item.orderedImages.map(\.originalFile) }

    @Test func aCutoutTakesThePhotosPlaceAndSavingKeepsTheOriginalApart() async throws {
        let item = try await savedItem()
        let before = names(item)
        let draft = ItemDraft(item, files: files)
        let made = try #require(await draft.removeBackground(of: draft.fields.photos[0], with: works)?.value)
        #expect(draft.fields.photos.map(\.file) == [made, before[1]] && draft.hasChanges)
        #expect(names(item) == before && files.exists(before[0]))
        #expect(draft.save())
        #expect(names(item) == [made, before[1]] && files.exists(made) && !files.exists(before[0]))
        let kept = try #require(item.orderedImages[0].keptFile)
        #expect(kept.hasPrefix("Originals/") && files.exists(kept) && files.load(kept, small: true) != nil && item.orderedImages[1].keptFile == nil)
        #expect(try allFiles() == Set([made, before[1], kept]))
    }

    /// Every photo in the folder, without the small copies.
    private func allFiles() throws -> Set<String> {
        func names(_ path: String) -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: files.folder.appending(path: path).path)) ?? [] }
        let all = names("").filter { !["Small", "Originals"].contains($0) } + names("Originals").map { "Originals/" + $0 }
        let small = names("Small").filter { $0 != "Originals" } + names("Small/Originals").map { "Originals/" + $0 }
        #expect(Set(all) == Set(small))
        return Set(all)
    }

    private func saveCutout(of item: Item, _ index: Int = 0) async throws {
        let draft = ItemDraft(item, files: files)
        _ = try #require(await draft.removeBackground(of: draft.fields.photos[index], with: works)?.value)
        #expect(draft.save())
    }

    @Test func anOriginalCanBePutBackLater() async throws {
        let item = try await savedItem()
        item.orderedImages[0].sourceURL = "https://shop.example/bag.jpg"
        item.orderedImages[0].isUploaded = false
        let data = try Data(contentsOf: files.original(names(item)[0]))
        try await saveCutout(of: item)
        let (cutout, other) = (names(item)[0], names(item)[1])
        let kept = try #require(item.orderedImages[0].keptFile)

        // Cancelling leaves the cutout, and its original.
        var draft = ItemDraft(item, files: files)
        #expect(!draft.hasChanges && draft.fields.photos[0].earlier.map(\.file) == [kept] && draft.fields.photos[1].earlier.isEmpty)
        draft.bringBack(draft.fields.photos[0])
        #expect(draft.hasChanges && draft.fields.photos[0].earlier.isEmpty)
        draft.discard()
        #expect(names(item) == [cutout, other] && files.exists(cutout) && files.exists(kept))

        // Other changes leave them too.
        draft = ItemDraft(item, files: files)
        draft.move(draft.fields.photos[0], to: 1)
        #expect(draft.save() && names(item) == [other, cutout] && item.orderedImages[1].keptFile == kept)

        draft = ItemDraft(item, files: files)
        draft.bringBack(draft.fields.photos[1])
        #expect(draft.save())
        let back = item.orderedImages[1]
        #expect(names(item) == [other, back.originalFile] && !back.originalFile.contains("/") && back.keptFile == nil && !back.isGenerated)
        #expect(back.sourceURL == "https://shop.example/bag.jpg" && !back.isUploaded)
        #expect(try Data(contentsOf: files.original(back.originalFile)) == data)
        #expect(try allFiles() == Set([other, back.originalFile]))
    }

    @Test func anOriginalSurvivesGoingBackAndForthInOneEdit() async throws {
        let item = try await savedItem()
        let data = try Data(contentsOf: files.original(names(item)[0]))
        try await saveCutout(of: item)
        let draft = ItemDraft(item, files: files)
        draft.bringBack(draft.fields.photos[0])
        _ = try #require(await draft.removeBackground(of: draft.fields.photos[0], with: works)?.value)
        #expect(draft.save())
        let kept = try #require(item.orderedImages[0].keptFile)
        #expect(try Data(contentsOf: files.original(kept)) == data && allFiles() == Set(names(item) + [kept]))
    }

    @Test func removingThePhotoOrTheItemRemovesTheOriginal() async throws {
        let item = try await savedItem()
        try await saveCutout(of: item)
        try await saveCutout(of: item, 1)
        #expect(try allFiles().count == 4)
        let draft = ItemDraft(item, files: files)
        draft.remove(draft.fields.photos[0])
        #expect(draft.save())
        #expect(try allFiles() == Set(item.images.flatMap(\.allFiles)) && allFiles().count == 2)
        try item.delete(files: files)
        #expect(try allFiles().isEmpty)
    }

    // MARK: Cover photo

    private let covers = PhotoCleaner { _ in .failure(.failed) } cover: { _, _ in .success(picture(isClear: true)) }

    @Test func aCoverIsMadeFromEveryPhotoAndGoesFirst() async throws {
        let container = try Storage.open(in: folder.url)
        folder.containers.append(container)
        let draft = ItemDraft(newIn: container.mainContext, files: files)
        #expect(draft.createCover(with: covers) == nil)
        await draft.add([Self.picture(500, 500), Self.picture(300, 300), Self.picture()])
        let before = draft.fields.photos
        draft.fields.unused = [draft.fields.photos.remove(at: 0)]
        (draft.fields.name, draft.fields.type, draft.fields.details) = ("Bag", "Totes", "Red leather.")
        (draft.fields.brand, draft.fields.notes) = ("Maker", "A secret")
        let sent = Mutex<[Data]>([])
        let task = draft.createCover(with: PhotoCleaner { _ in .failure(.failed) } cover: { photos, product in
            sent.withLock { $0 = photos }
            #expect(product == .init(name: "Bag", type: "Totes", details: "Red leather."))
            return .success(Self.picture(isClear: true))
        })
        #expect(!draft.canSave && draft.progress?.hasPrefix("Creating the cover.") == true)
        #expect(draft.isCreatingCover && !draft.save() && draft.message == ItemDraft.stillCreating && draft.createCover(with: covers) == nil)
        let made = try #require(await task?.value)
        // The used ones go first.
        let expected = try [before[1], before[2], before[0]].map { try Data(contentsOf: files.original($0.file)) }
        #expect(sent.withLock { $0 } == expected)
        #expect(draft.fields.photos.map(\.file) == [made, before[1].file, before[2].file] && draft.fields.unused == [before[0]])
        #expect(PhotoCleaner.isClear(try #require(files.load(made, small: true))))
        #expect(draft.save())
        let item = try #require(draft.item)
        #expect(names(item) == [made, before[1].file, before[2].file] && item.orderedImages.map(\.isGenerated) == [true, false, false])
        #expect(item.orderedImages[0].keptFile == nil && files.exists(made))
    }

    @Test func editCanMakeACoverAndCancelIt() async throws {
        let item = try await savedItem()
        let (before, saved) = (names(item), try allFiles())
        var draft = ItemDraft(item, files: files)
        let undo = UndoManager()
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        let made = try #require(await draft.createCover(undo: undo, with: covers)?.value)
        undo.endUndoGrouping()
        #expect(draft.fields.photos.map(\.file) == [made] + before && names(item) == before)
        undo.undo()
        #expect(draft.fields.photos.map(\.file) == before)
        undo.redo()
        draft.discard()
        #expect(try names(item) == before && allFiles() == saved)

        draft = ItemDraft(item, files: files)
        let cover = try #require(await draft.createCover(with: covers)?.value)
        #expect(draft.save() && names(item) == [cover] + before && item.orderedImages[0].isGenerated)
        // An earlier cover isn't one of the shop's photos, so the next one isn't made from it.
        let count = Mutex(0)
        draft = ItemDraft(item, files: files)
        _ = await draft.createCover(with: PhotoCleaner { _ in .failure(.failed) } cover: { photos, _ in
            count.withLock { $0 = photos.count }
            return .failure(.busy)
        })?.value
        #expect(count.withLock { $0 } == 2)
        // A failure says so and changes nothing.
        #expect(!draft.hasChanges && draft.message == PhotoCleaner.Problem.busy.coverMessage && draft.message.contains("Your photos are as they were"))
    }

    @Test func aStoppedCoverLeavesNothing() async throws {
        let item = try await savedItem()
        let saved = try allFiles()
        let draft = ItemDraft(item, files: files)
        let task = draft.createCover(with: PhotoCleaner { _ in .failure(.failed) } cover: { _, _ in
            try? await Task.sleep(for: .milliseconds(50))
            return .success(Self.picture(isClear: true))
        })
        draft.stopCreatingCover()
        #expect(await task?.value == nil && !draft.isCreatingCover && !draft.hasChanges)
        #expect(try allFiles() == saved)
    }

    @Test func aCoverKeepsItsFrameAndNeedsAClearBackground() async throws {
        let photo = Self.picture(3000, 2000)
        let made = await PhotoCleaner.cover(from: Array(repeating: photo, count: 20)) { pngs in
            #expect(pngs.count == 16)
            let size = NSBitmapImageRep(data: pngs[0]).map { [$0.pixelsWide, $0.pixelsHigh] }
            #expect(size == [1024, 683])
            return .success(Self.picture(800, 800, isClear: true))
        }
        let image = try #require(NSBitmapImageRep(data: try made.get()))
        #expect(image.pixelsWide == 800 && image.pixelsHigh == 800)
        #expect(await PhotoCleaner.cover(from: [photo]) { _ in .success(photo) } == .failure(.unclean))
        #expect(await PhotoCleaner.cover(from: [Data([1])]) { _ in .success(photo) } == .failure(.failed))
    }

    @Test func aBackupHasTheOriginals() async throws {
        let item = try await savedItem()
        try await saveCutout(of: item)
        let kept = try #require(item.orderedImages[0].keptFile)
        let backup = folder.url.appending(path: "Backup"), second = folder.url.appending(path: "Second")
        try Backup.make(at: backup, from: folder.url, csv: "")
        #expect(try Backup.check(backup) == Backup.Contents(items: 1, photos: 2, missing: 0))
        try FileManager.default.createDirectory(at: second, withIntermediateDirectories: true)
        try Backup.prepareRestore(of: backup, in: second)
        let container = try Storage.open(in: second)
        folder.containers.append(container)
        let restored = try #require(try container.mainContext.fetch(FetchDescriptor<Item>()).first)
        let copies = ImageFiles(folder: second.appending(path: "Images"))
        #expect(restored.orderedImages[0].keptFile == kept && copies.exists(kept))
        let draft = ItemDraft(restored, files: copies)
        draft.bringBack(draft.fields.photos[0])
        #expect(draft.save() && restored.orderedImages[0].keptFile == nil)

        // A copy without the original isn't complete.
        files.delete(kept)
        #expect(try Backup.check(backup).missing == 0)
        try FileManager.default.removeItem(at: backup.appending(path: "Images/Originals"))
        #expect(try Backup.check(backup).missing == 1)
    }

    @Test func aVersion5CollectionIsBackedUpAndMoved() throws {
        do {
            let schema = Schema(versionedSchema: SchemaV5.self)
            let old = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, url: folder.url.appending(path: "Magpie.store")))
            let item = SchemaV5.Item(position: 0, name: "Ring", category: "Jewelry")
            old.mainContext.insert(item)
            item.images.append(SchemaV5.ItemImage(originalFile: "ring.png", order: 0, isUploaded: true))
            try old.mainContext.save()
        }
        let container = try Storage.open(in: folder.url)
        folder.containers.append(container)
        let item = try #require(try container.mainContext.fetch(FetchDescriptor<Item>()).first)
        #expect(item.name == "Ring" && names(item) == ["ring.png"] && item.images[0].keptFile == nil && !item.images[0].keptIsUploaded)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.url.appending(path: "Backups").path).count == 1)
    }

    @Test func bringingItBackOrCancellingKeepsTheOriginal() async throws {
        let item = try await savedItem()
        let before = names(item)
        var draft = ItemDraft(item, files: files)
        let made = try #require(await draft.removeBackground(of: draft.fields.photos[0], with: works)?.value)
        #expect(draft.bringBack(draft.fields.photos[0]) == before[0])
        #expect(draft.fields.photos.map(\.file) == before && !draft.hasChanges)
        #expect(draft.save())
        #expect(names(item) == before && !files.exists(made))

        draft = ItemDraft(item, files: files)
        let second = try #require(await draft.removeBackground(of: draft.fields.photos[1], with: works)?.value)
        draft.discard()
        #expect(names(item) == before && before.allSatisfy(files.exists) && !files.exists(second))
    }

    @Test(arguments: [PhotoCleaner.Problem.noKey, .keyNotAccepted, .noCredit, .notVerified, .refused, .offline, .unclean])
    func aProblemIsShownAndThePhotoStays(problem: PhotoCleaner.Problem) async throws {
        let item = try await savedItem()
        let draft = ItemDraft(item, files: files)
        #expect(await draft.removeBackground(of: draft.fields.photos[0], with: PhotoCleaner { _ in .failure(problem) })?.value == nil)
        #expect(draft.message == problem.message && !draft.hasChanges)
        // The red box is around that photo only, and goes with the next try.
        #expect(draft.photoProblems == [draft.fields.photos[0].id: problem] && draft.coverProblem == nil)
        let again = draft.removeBackground(of: draft.fields.photos[0], with: PhotoCleaner { _ in .success(Self.picture(isClear: true)) })
        #expect(draft.photoProblems.isEmpty)
        #expect(await again?.value != nil && draft.photoProblems.isEmpty)
        _ = await draft.createCover(with: PhotoCleaner { _ in .failure(.failed) } cover: { _, _ in .failure(problem) })?.value
        #expect(draft.coverProblem == problem && draft.message == problem.coverMessage)
        draft.discard()
        #expect(draft.coverProblem == nil)

        let find = NewFind()
        await find.add { [Self.picture()] }.value
        await find.removeBackground(of: find.photos[0], with: PhotoCleaner { _ in .failure(problem) })?.value
        #expect(find.message == problem.message && find.photos[0].original == nil)
        #expect(find.photoProblems == [find.photos[0].id: problem])
    }

    @Test func savingWaitsAndStoppingLeavesThePhoto() async throws {
        let item = try await savedItem()
        let before = names(item)
        let draft = ItemDraft(item, files: files)
        let slow = PhotoCleaner { _ in
            try? await Task.sleep(for: .seconds(20))
            return .success(Self.picture(isClear: true))
        }
        #expect(draft.canSave && draft.progress == nil)
        let task = draft.removeBackground(of: draft.fields.photos[0], with: slow)
        #expect(draft.isRemovingBackground(of: draft.fields.photos[0]))
        #expect(!draft.canSave && draft.progress?.hasPrefix("Removing the background.") == true)
        // A second click on the same photo sends nothing.
        #expect(draft.removeBackground(of: draft.fields.photos[0], with: slow) == nil)
        #expect(!draft.save() && draft.message == ItemDraft.stillRemoving)
        draft.stopRemovingBackground(of: draft.fields.photos[0])
        #expect(await task?.value == nil)
        #expect(!draft.isRemovingBackground(of: draft.fields.photos[0]) && draft.fields.photos.map(\.file) == before)
        #expect(draft.canSave && draft.progress == nil && draft.save())
    }

    @Test func theAddPageKeepsTheOriginalUntilTheItemIsSaved() async throws {
        let container = try Storage.open(in: folder.url)
        folder.containers.append(container)
        let find = NewFind()
        await find.add { [Self.picture()] }.value
        let original = find.photos[0].data
        await find.removeBackground(of: find.photos[0], with: works)?.value
        #expect(find.photos[0].data != original && find.photos[0].original?.data == original)
        find.bringBack(find.photos[0])
        #expect(find.photos[0].data == original && find.photos[0].original == nil)
        await find.removeBackground(of: find.photos[0], with: works)?.value

        let draft = ItemDraft(newIn: container.mainContext, link: "", files: files)
        await draft.add(find.photos.map { ItemDraft.NewPhoto(data: $0.data, original: $0.original?.data) })
        let photo = draft.fields.photos[0]
        let earlier = try #require(photo.earlier.first)
        #expect(files.exists(photo.file) && files.exists(earlier.file))
        draft.fields.name = "Bag"
        #expect(draft.save())
        #expect(files.exists(photo.file) && !files.exists(earlier.file))
        let saved = try #require(draft.item?.orderedImages.first)
        #expect(try saved.originalFile == photo.file && Data(contentsOf: files.original(#require(saved.keptFile))) == original)
    }

    @Test func onlyPixelsAreSent() async throws {
        let place: [CFString: Any] = [kCGImagePropertyGPSLatitude: 51.5, kCGImagePropertyGPSLatitudeRef: "N"]
        let photo = Self.picture(1200, 800, properties: [
            kCGImagePropertyGPSDictionary: place, kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "secret-comment"],
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFArtist: "secret-artist"],
        ])
        func properties(_ data: Data) throws -> [CFString: Any] {
            let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
            return CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        }
        #expect(try properties(photo)[kCGImagePropertyGPSDictionary] != nil)
        let (png, size) = try #require(await PhotoCleaner.prepare(photo))
        let sent = try properties(png)
        #expect(sent[kCGImagePropertyGPSDictionary] == nil && sent[kCGImagePropertyTIFFDictionary] == nil)
        #expect(png.range(of: Data("secret".utf8)) == nil)
        #expect(sent[kCGImagePropertyPixelWidth] as? Int == size.width && sent[kCGImagePropertyPixelHeight] as? Int == size.height)
    }

    @Test func onlyARealCutoutIsAccepted() async throws {
        let photo = Self.picture()
        #expect(await PhotoCleaner.finish(Self.picture(isClear: true), of: photo) != nil)
        #expect(await PhotoCleaner.finish(photo, of: photo) == nil)
        #expect(await PhotoCleaner.finish(samplePNG(), of: photo) == nil)
        #expect(await PhotoCleaner.finish(Data("no".utf8), of: photo) == nil)
    }

    /// The item stays where it was in the frame, whatever the photo's shape. The square is a quarter in from every side.
    @Test(arguments: [(1000, 1000), (600, 400), (301, 777), (2000, 1333), (2000, 400)])
    func aCutoutKeepsThePhotosFrame(width: Int, height: Int) async throws {
        let sent = PhotoCleaner { photo in
            await PhotoCleaner.clean(photo) { png, size in
                // Sends back what it was given, with the plain background made see-through.
                guard let source = CGImageSourceCreateWithData(png as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                      let clear = Self.withoutLight(image) else { return .failure(.failed) }
                #expect(image.width == size.width && image.height == size.height)
                return .success(clear)
            }
        }
        let made = try await sent.clean(Self.picture(width, height)).get()
        let source = try #require(CGImageSourceCreateWithData(made as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(abs(Double(image.width) / Double(image.height) / (Double(width) / Double(height)) - 1) < 0.01)
        #expect(PhotoCleaner.isClear(image))
        let item = try #require(Self.solidPart(image))
        for (found, expected) in [(item.minX, 0.25), (item.minY, 0.25), (item.width, 0.5), (item.height, 0.5)] { #expect(abs(found - expected) < 0.01) }
    }

    nonisolated private static func pixels(_ image: CGImage) -> CGContext? {
        let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context
    }

    nonisolated private static func withoutLight(_ image: CGImage) -> Data? {
        guard let context = pixels(image), let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        for i in stride(from: 0, to: image.width * image.height * 4, by: 4) where bytes[i + 1] > 128 { for c in 0..<4 { bytes[i + c] = 0 } }
        let data = NSMutableData()
        guard let cut = context.makeImage(), let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, cut, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// The part that isn't see-through, as shares of the picture.
    nonisolated private static func solidPart(_ image: CGImage) -> CGRect? {
        guard let bytes = pixels(image).flatMap({ context in context.data.map { Data(bytes: $0, count: image.width * image.height * 4) } }) else { return nil }
        var (left, right, top, bottom) = (image.width, -1, image.height, -1)
        for y in 0..<image.height { for x in 0..<image.width where bytes[(y * image.width + x) * 4 + 3] > 128 {
            (left, right, top, bottom) = (min(left, x), max(right, x), min(top, y), max(bottom, y))
        } }
        let (w, h) = (Double(image.width), Double(image.height))
        return CGRect(x: Double(left) / w, y: Double(top) / h, width: Double(right - left + 1) / w, height: Double(bottom - top + 1) / h)
    }

    @Test func theSparkleIsOnlyForPhotosWithABackground() async throws {
        /// `item` is the part that's drawn on, as shares of the picture.
        func image(_ item: CGRect, on background: CGColor? = nil, hasAlpha: Bool = true) throws -> CGImage {
            let alpha = hasAlpha ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast
            let context = try #require(CGContext(data: nil, width: 600, height: 800, bitsPerComponent: 8, bytesPerRow: 0,
                                                 space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: alpha.rawValue))
            if let background {
                context.setFillColor(background)
                context.fill(CGRect(x: 0, y: 0, width: 600, height: 800))
            }
            context.setFillColor(gray: 0.2, alpha: 1)
            context.fill(CGRect(x: item.minX * 600, y: item.minY * 800, width: item.width * 600, height: item.height * 800))
            return try #require(context.makeImage())
        }
        let middle = CGRect(x: 0.2, y: 0.2, width: 0.6, height: 0.6)
        #expect(try PhotoCleaner.isClear(image(middle)))
        // Touching the bottom, and the bottom and one side.
        #expect(try PhotoCleaner.isClear(image(CGRect(x: 0.1, y: 0, width: 0.8, height: 0.9))))
        #expect(try PhotoCleaner.isClear(image(CGRect(x: 0, y: 0, width: 0.7, height: 0.6))))
        // Being able to be see-through isn't enough.
        #expect(try !PhotoCleaner.isClear(image(middle, on: CGColor(gray: 1, alpha: 1))))
        #expect(try !PhotoCleaner.isClear(image(middle, on: CGColor(gray: 1, alpha: 1), hasAlpha: false)))
        #expect(try !PhotoCleaner.isClear(image(middle, on: CGColor(srgbRed: 0.2, green: 0.4, blue: 0.7, alpha: 1))))

        let find = NewFind()
        await find.add { [Self.picture(), Self.picture(isClear: true)] }.value
        #expect(find.photos.map(\.isClear) == [false, true])
    }

    @Test func atMostThreeAreAskedAtOnce() async {
        actor Count {
            var now = 0, most = 0, all = 0
            func start() { now += 1; all += 1; most = max(most, now) }
            func end() { now -= 1 }
        }
        let count = Count()
        // Its own turns, because other tests take some of the shared ones.
        let turns = PhotoCleaner.Turns()
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<7 {
                group.addTask {
                    _ = await PhotoCleaner.clean(Self.picture(300, 300), turns: turns) { _, _ in
                        await count.start()
                        try? await Task.sleep(for: .milliseconds(80))
                        await count.end()
                        return .failure(.failed)
                    }
                }
            }
        }
        let (most, all) = await (count.most, count.all)
        #expect(most == 3 && all == 7)
    }

    @Test func openWorkIsNoted() {
        #expect(OpenWork.summary == "nothing")
        OpenWork.settings.set(true)
        OpenWork.addPage.set(true)
        #expect(OpenWork.summary == "addPage settings")
        OpenWork.settings.set(false)
        OpenWork.addPage.set(false)
        #expect(OpenWork.summary == "nothing")
    }
}
