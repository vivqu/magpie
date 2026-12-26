import AppKit
import MagpieCore
import SwiftData
import SwiftUI
import Testing
@testable import Magpie

@MainActor @Suite struct RelatedTests {
    let folder: TemporaryFolder
    let context: ModelContext
    let items: [Item]

    init() throws {
        folder = try TemporaryFolder()
        let container = try Storage.open(inMemory: true)
        folder.containers = [container]
        context = container.mainContext
        items = [("Boots", "Jocie", "Boots"), ("Silk slip dress", "L’Agence", "Dresses"), ("Blue dress", "Kaoa", "Dresses"), ("Eole hoops", "Polène", "Earrings")]
            .enumerated().map { Item(position: $0, name: $1.0, brand: $1.1, category: "Any", type: $1.2) }
        items.forEach(context.insert)
        try context.save()
    }

    private func links() throws -> [ItemLink] { try context.fetch(FetchDescriptor<ItemLink>()) }

    @Test func linksWorkBothWays() throws {
        items[2].relate(to: items[0])
        items[0].relate(to: items[1])
        items[0].relate(to: items[2])
        items[0].relate(to: items[0])
        try context.save()
        #expect(items[0].related.map(\.name) == ["Silk slip dress", "Blue dress"])
        #expect(items[1].related.map(\.name) == ["Boots"] && items[2].related.map(\.name) == ["Boots"] && items[3].related.isEmpty)
        #expect(try links().count == 2)
    }

    @Test func maggieNeverBringsBackARemovedLink() throws {
        #expect(items[0].suggest(items[1]))
        #expect(!items[1].suggest(items[0]))
        #expect(try links().allSatisfy { $0.madeByMaggie })
        items[1].unrelate(from: items[0])
        try context.save()
        #expect(items[0].related.isEmpty && items[1].related.isEmpty)
        #expect(!items[0].suggest(items[1]) && !items[1].suggest(items[0]) && items[0].related.isEmpty)
        // Vivian can, and then it's Vivian's link.
        items[1].relate(to: items[0])
        #expect(items[0].related.map(\.name) == ["Silk slip dress"])
        #expect(try links().map(\.madeByMaggie) == [false])
    }

    @Test func aLinkMadeByHandStaysVivians() throws {
        items[0].relate(to: items[1])
        #expect(!items[0].suggest(items[1]))
        #expect(try links().map(\.madeByMaggie) == [false])
    }

    @Test func nothingChangesUntilSave() throws {
        items[0].relate(to: items[1])
        try context.save()
        let draft = ItemDraft(items[0])
        draft.fields.related = [items[3]]
        #expect(draft.hasChanges && items[0].related.map(\.name) == ["Silk slip dress"])
        // Linked from elsewhere while the form was open.
        items[2].relate(to: items[0])
        #expect(draft.save())
        #expect(items[0].related.map(\.name) == ["Blue dress", "Eole hoops"] && items[3].related.map(\.name) == ["Boots"])

        let new = ItemDraft(newIn: context)
        new.fields.name = "Tights"
        new.fields.related = [items[0]]
        #expect(new.save() && new.item?.related.map(\.name) == ["Boots"])
        try items[0].delete()
        #expect(new.item?.related.isEmpty == true)
    }

    @Test func aNewItemIsLinkedAfterItsSaved() async throws {
        let new = ItemDraft(newIn: context, link: "https://shop.example/tights")
        new.fields.name = "Tights"
        #expect(new.save())
        let item = try #require(new.item)
        items[3].unrelate(from: item)
        #expect(item.suggest(items[1]))
        item.unrelate(from: items[1])
        // The new one comes first, so the others are asked about in their own order. One was removed by Vivian.
        await RelatedFinder.run(for: item, in: context) { asked, others in
            #expect(asked.name == "Tights" && others.map(\.name) == ["Boots", "Silk slip dress", "Blue dress", "Eole hoops"])
            return [1, 0, 7]
        }
        #expect(item.related.map(\.name) == ["Boots"] && item.linksOut.filter { !$0.isRemoved }.allSatisfy(\.madeByMaggie))
        #expect(!context.hasChanges)

        // No answer, or an item that's gone by the time it comes, changes nothing.
        await RelatedFinder.run(for: item, in: context) { _, _ in nil }
        await RelatedFinder.run(for: item, in: context) { _, _ in
            try? item.delete()
            return [2]
        }
        #expect(items[2].related.isEmpty && items[0].related.isEmpty)
    }

    @Test func newItemsArentCheckedUnlessItsSwitchedOn() { #expect(!RelatedFinder.isOn) }

    @Test func onlyItemsWithALinkAreAskedAbout() async throws {
        await RelatedFinder.run(for: items[0], in: context) { _, _ in
            Issue.record("Asked Claude")
            return nil
        }
    }

    @Test func searching() {
        func found(_ text: String, leavingOut: [Item?] = []) -> [String] { ItemSearch.matches(text, in: items, leavingOut: leavingOut).map(\.name) }
        #expect(found("dress") == ["Silk slip dress", "Blue dress"])
        #expect(found("kaoa DRESS") == ["Blue dress"] && found("polene") == ["Eole hoops"] && found("earr") == ["Eole hoops"])
        #expect(found("dress", leavingOut: [items[1], nil]) == ["Blue dress"])
        #expect(found("  ").isEmpty && found("lamp").isEmpty)
        let many = (0..<20).map { Item(position: $0, name: "Dress \($0)", category: "Clothes") }
        #expect(ItemSearch.matches("dress", in: many, leavingOut: []).count == 20)
    }

    @Test func cookbooksCanBeChosenBeforeAnythingIsOne() {
        #expect(EditPage.types(of: items) == ["Any": ["Boots", "Dresses", "Earrings"], "Hobbies": ["Cookbooks"]])
        let book = Item(position: 9, name: "Korean Home Cooking", category: "Hobbies", type: "Cookbooks")
        #expect(EditPage.types(of: [book])["Hobbies"] == ["Cookbooks"])
        #expect(ItemSearch.matches("cookbook", in: items + [book], leavingOut: []).map(\.name) == ["Korean Home Cooking"])
    }

    @Test func aLinkCanBeTurnedOffAndOnAgain() throws {
        items[2].relate(to: items[0])
        items[2].relate(to: items[3])
        try context.save()
        let draft = ItemDraft(items[2])
        draft.toggleRelated(items[0])
        #expect(draft.fields.related.map(\.name) == ["Eole hoops"] && draft.hasChanges)
        draft.toggleRelated(items[0])
        #expect(draft.fields.related.map(\.name) == ["Boots", "Eole hoops"] && !draft.hasChanges)
        // Nothing is stored until Save, and Cancel leaves the links alone.
        draft.toggleRelated(items[3])
        #expect(items[2].related.count == 2)
        draft.discard()
        #expect(items[2].related.count == 2)
        let saved = ItemDraft(items[2])
        saved.toggleRelated(items[3])
        #expect(saved.save() && items[2].related.map(\.name) == ["Boots"])
    }

    @Test func arrowKeysKeepTheMatchInTheBox() {
        #expect(MatchList.height == 208)
        #expect(MatchList.offset(showing: 0, from: 0) == nil && MatchList.offset(showing: 3, from: 0) == nil)
        #expect(MatchList.offset(showing: 4, from: 0) == 52 && MatchList.offset(showing: 4, from: 52) == nil)
        #expect(MatchList.offset(showing: 0, from: 52) == 0)
    }

    @Test func theScrollBarShowsOnlyWhenThereIsMore() throws {
        #expect(MatchList.bar(count: 1, offset: 0) == nil && MatchList.bar(count: 4, offset: 0) == nil)
        let top = try #require(MatchList.bar(count: 5, offset: 0)), end = try #require(MatchList.bar(count: 5, offset: 52))
        #expect(top.start == 2 && abs(end.start + end.length - 206) < 0.01)
        // Bouncing past the end keeps it inside.
        #expect(try #require(MatchList.bar(count: 90, offset: 99_999)).start < 206)
    }

    @Test(arguments: [CGSize(width: 480, height: 428), CGSize(width: 860, height: 628), CGSize(width: 1500, height: 1000)])
    func picturesNeverOverlap(size: CGSize) {
        for count in 1...12 {
            let layout = RelatedLayout(count: count, in: size)
            #expect(layout.pictures.count == min(count, RelatedLayout.most))
            let all = layout.pictures + [layout.main]
            for (index, frame) in all.enumerated() {
                #expect(CGRect(origin: .zero, size: size).contains(frame))
                // Clear of the back button too.
                #expect(!frame.intersects(CGRect(x: 0, y: 0, width: 44, height: 55)) || size.width < 500)
                for other in all[..<index] { #expect(!frame.intersects(other), "\(count) pictures") }
            }
            #expect(layout.main.width < RelatedLayout(count: 0, in: size).main.width)
        }
    }

    @Test func maggiesPairsAreAddedOnce() throws {
        func end(_ item: Item) -> LinkPass.Results.End { .init(id: "", name: item.name, brand: item.brand) }
        let results = LinkPass.Results(pairs: [[end(items[0]), end(items[1])], [end(items[1]), .init(id: "", name: "Gone", brand: "")]], outcome: "read", dollars: 0)
        #expect(LinkPass.add(results, to: items) == 1 && LinkPass.add(results, to: items) == 0)
        #expect(try links().map(\.madeByMaggie) == [true])
        #expect(RelatedFinder.sent(items[0]) == Maggie.SavedItem(name: "Boots", brand: "Jocie", category: "Any", type: "Boots", details: ""))
    }
}

@Suite struct ReduceMotionTests {
    @Test func everythingGoesStraightThere() {
        for motion in [LoadingScreen.Motion.columns, .items] {
            for isEarly in [true, false] {
                #expect(Movement.loadingDrift(motion, hasScrolled: !isEarly, reduceMotion: true) == 0)
                #expect(Movement.areColumnsShown(motion, hasAppeared: !isEarly, reduceMotion: true))
                #expect((0..<6).allSatisfy { Movement.isLoadingTileShown($0, motion, progress: isEarly ? 0 : 1, reduceMotion: true) })
            }
        }
        #expect(Movement.loadingFade(reduceMotion: true) == nil && Movement.related(reduceMotion: true) == nil)
        #expect(Movement.photosMakingRoom(reduceMotion: true) == nil && Movement.photoLifting(reduceMotion: true) == nil && Movement.photoDropped(reduceMotion: true) == nil)
        #expect(Movement.magpieLeaving(reduceMotion: true) == nil && Movement.wallShuffled(reduceMotion: true) == nil && Movement.wallLetGo(reduceMotion: true) == nil)
        #expect(Movement.liftedScale(reduceMotion: true) == 1)
    }

    @Test func otherwiseItMoves() {
        #expect(Movement.loadingDrift(.columns, hasScrolled: false, reduceMotion: false) != Movement.loadingDrift(.columns, hasScrolled: true, reduceMotion: false))
        #expect(!Movement.areColumnsShown(.columns, hasAppeared: false, reduceMotion: false) && Movement.areColumnsShown(.items, hasAppeared: false, reduceMotion: false))
        // One by one, as loading goes on.
        #expect((0..<6).map { Movement.isLoadingTileShown($0, .items, progress: 0.5, reduceMotion: false) } == [true, true, true, true, false, false])
        #expect(Movement.loadingFade(reduceMotion: false) != nil && Movement.related(reduceMotion: false) != nil && Movement.liftedScale(reduceMotion: false) > 1)
    }
}
