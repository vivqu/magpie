import AppKit
import ImageIO
import MagpieCore
import SwiftData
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

    @Test func aCutoutTakesThePhotosPlaceAndSavingDropsTheOriginal() async throws {
        let item = try await savedItem()
        let before = names(item)
        let draft = ItemDraft(item, files: files)
        let made = try #require(await draft.removeBackground(of: draft.fields.photos[0], with: works)?.value)
        #expect(draft.fields.photos.map(\.file) == [made, before[1]] && draft.hasChanges)
        #expect(names(item) == before && files.exists(before[0]))
        #expect(draft.save())
        #expect(names(item) == [made, before[1]] && files.exists(made) && !files.exists(before[0]))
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

        let find = NewFind()
        await find.add { [Self.picture()] }.value
        await find.removeBackground(of: find.photos[0], with: PhotoCleaner { _ in .failure(problem) })?.value
        #expect(find.message == problem.message && find.photos[0].original == nil)
    }

    @Test func savingWaitsAndStoppingLeavesThePhoto() async throws {
        let item = try await savedItem()
        let before = names(item)
        let draft = ItemDraft(item, files: files)
        let slow = PhotoCleaner { _ in
            try? await Task.sleep(for: .seconds(20))
            return .success(Self.picture(isClear: true))
        }
        let task = draft.removeBackground(of: draft.fields.photos[0], with: slow)
        #expect(draft.isRemovingBackground(of: draft.fields.photos[0]))
        // A second click on the same photo sends nothing.
        #expect(draft.removeBackground(of: draft.fields.photos[0], with: slow) == nil)
        #expect(!draft.save() && draft.message == ItemDraft.stillRemoving)
        draft.stopRemovingBackground(of: draft.fields.photos[0])
        #expect(await task?.value == nil)
        #expect(!draft.isRemovingBackground(of: draft.fields.photos[0]) && draft.fields.photos.map(\.file) == before)
        #expect(draft.save())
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
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<7 {
                group.addTask {
                    _ = await PhotoCleaner.clean(Self.picture(300, 300)) { _, _ in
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
