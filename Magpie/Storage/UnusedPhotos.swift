import Foundation
import SwiftData

/// Magpie used to keep the photos Maggie left out. This deletes the ones from then: file, small copy and web address.
@MainActor
enum UnusedPhotos {
    static func delete(in context: ModelContext, files: ImageFiles = .shared) throws -> (photos: Int, items: Int) {
        let all = try context.fetch(FetchDescriptor<ItemImage>())
        let unused = all.filter(\.isUnused)
        let names = Set(unused.flatMap { [$0.originalFile, $0.cutoutFile].compactMap { $0 } })
        let inUse = Set(all.filter { !$0.isUnused }.flatMap { [$0.originalFile, $0.cutoutFile].compactMap { $0 } })
        let items = Set(unused.compactMap { $0.item?.persistentModelID }).count
        for image in unused {
            image.item?.images.removeAll { $0 === image }
            context.delete(image)
        }
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        // Files go only once the change is safely stored.
        names.subtracting(inUse).forEach(files.delete)
        return (unused.count, items)
    }
}
