import CoreGraphics
import Foundation
import ImageIO
import MagpieCore
import UniformTypeIdentifiers
import Vision

/// Keeps one photo for each angle of a product, then one of a person with it. Clothes shown only on a person keep a front and a back. Maggie chooses when she's allowed to.
/// Otherwise the Mac only drops repeats and extra people.
struct PhotoChooser: Sendable {
    var files = ImageFiles.shared
    var choose: ShopReader.Choose = ShopReader.live.choose

    /// Claude counts pixels, and this is plenty to tell a front from a back.
    static let sentSide = 512
    /// How alike two photos are before one counts as a repeat. 0 is identical.
    private static let alike = 0.25

    struct Result: Sendable {
        var choice: Maggie.PhotoChoice
        var problem: Maggie.Problem?
        var isMaggies = false
    }

    /// `own` are photos the user added. They're compared here and never sent, and a shop's photo that looks the same is left out.
    @concurrent func pick(from names: [String], own: [String] = [], of product: Maggie.Product) async -> Result {
        let images = names.map { files.load($0, small: true) }
        var result = Result(choice: Maggie.PhotoChoice(keep: Array(names.indices)))
        guard !names.isEmpty else { return result }
        if names.count > 1 {
            let photos = images.compactMap { $0.flatMap(Self.jpeg) }
            let answer = photos.count == names.count ? await choose(photos, product) : nil
            switch answer {
            case .success(let choice): result = Result(choice: choice, isMaggies: true)
            case .failure(let problem): result.problem = problem
            case nil: break
            }
            if !result.isMaggies { result.choice.keep = await Self.withoutRepeats(images) }
        }
        if !own.isEmpty {
            var prints: [FeaturePrintObservation] = []
            for name in own { if let print = await Self.print(files.load(name, small: true)) { prints.append(print) } }
            var keep: [Int] = []
            for index in result.choice.keep where await !Self.isRepeat(Self.print(images[index]), of: prints) { keep.append(index) }
            result.choice.keep = keep
        }
        return result
    }

    /// The first of any photos that look the same, then the first with a person in it.
    private static func withoutRepeats(_ images: [CGImage?]) async -> [Int] {
        var (products, person): ([Int], Int?) = ([], nil)
        var prints: [FeaturePrintObservation] = []
        for (index, image) in images.enumerated() {
            guard let image else {
                products.append(index)
                continue
            }
            let print = await print(image)
            if await isRepeat(print, of: prints) { continue }
            if let print { prints.append(print) }
            if await PhotoFit.hasPerson(image) { person = person ?? index } else { products.append(index) }
        }
        return products + (person.map { [$0] } ?? [])
    }

    private static func print(_ image: CGImage?) async -> FeaturePrintObservation? {
        guard let image else { return nil }
        return try? await GenerateImageFeaturePrintRequest().perform(on: image)
    }

    private static func isRepeat(_ print: FeaturePrintObservation?, of others: [FeaturePrintObservation]) async -> Bool {
        guard let print else { return false }
        return others.contains { ((try? $0.distance(to: print)) ?? 1) < alike }
    }

    /// A small copy on white, since a JPEG can't be see-through.
    static func jpeg(_ image: CGImage) -> Data? {
        let scale = min(1, CGFloat(sentSide) / CGFloat(max(image.width, image.height)))
        let size = CGSize(width: max(1, (CGFloat(image.width) * scale).rounded()), height: max(1, (CGFloat(image.height) * scale).rounded()))
        guard let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(origin: .zero, size: size))
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(origin: .zero, size: size))
        let data = NSMutableData()
        guard let copy = context.makeImage(),
              let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, copy, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
