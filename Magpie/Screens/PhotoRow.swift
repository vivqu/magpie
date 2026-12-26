import SwiftUI

/// Where each photo goes: left to right, then onto another line when there's no room.
struct PhotoPlaces: Equatable {
    static let tile = Theme.Size.photoTile
    static let gap = Theme.Space.m
    let columns: Int

    init(width: CGFloat) { columns = max(1, Int((width + Self.gap) / (Self.tile.width + Self.gap))) }

    func origin(_ index: Int) -> CGPoint {
        CGPoint(x: CGFloat(index % columns) * (Self.tile.width + Self.gap), y: CGFloat(index / columns) * (Self.tile.height + Self.gap))
    }

    func height(_ count: Int) -> CGFloat {
        CGFloat((max(count, 1) - 1) / columns + 1) * (Self.tile.height + Self.gap) - Self.gap
    }

    /// The place nearest a tile that's being dragged, out of the ones that hold photos.
    func nearest(to origin: CGPoint, count: Int) -> Int {
        let column = min(max(Int((origin.x / (Self.tile.width + Self.gap)).rounded()), 0), columns - 1)
        let line = max(Int((origin.y / (Self.tile.height + Self.gap)).rounded()), 0)
        return min(line * columns + column, max(count - 1, 0))
    }
}

/// The photos in Edit and on the save screen, in order. The first is the main one.
/// A click shows a photo large. Holding or dragging it moves it.
struct PhotoRow: View {
    let draft: ItemDraft
    let shown: String?
    let isDropTarget: Bool
    let preview: (String?) -> Void
    /// Shows a photo large without taking the keyboard from what's being typed.
    let present: (String) -> Void
    let upload: () -> Void

    private struct Drag: Equatable {
        let id: String
        let start: Int
        var translation = CGSize.zero
        var isLifted = false
    }

    @State private var width: CGFloat = 0
    @State private var showsUnused = false
    @State private var drag: Drag?
    /// Set while a drag ends, so letting go doesn't also count as a click.
    @State private var hasJustDragged = false
    /// The last first photo that was looked at for a background.
    @State private var looked = ""
    @Environment(\.undoManager) private var undo
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var photos: [ItemDraft.Photo] { draft.fields.photos }
    /// Shown until the first photo is one without a background, because that's the cover.
    private var hasCoverTile: Bool {
        guard !draft.waiting.contains(.photos) else { return false }
        if draft.isCreatingCover { return true }
        // Read so that a photo's answer shows up once it's known.
        _ = looked
        return photos.first.map { PhotoCleaner.knownClear($0.shown) == false } ?? false
    }

    private var places: PhotoPlaces { PhotoPlaces(width: width) }

    /// Where the dragged photo would land.
    private var target: Int? {
        guard let drag, drag.isLifted else { return nil }
        return places.nearest(to: position(of: drag), count: photos.count)
    }

    private func position(of drag: Drag) -> CGPoint {
        let start = places.origin(drag.start)
        return CGPoint(x: start.x + drag.translation.width, y: start.y + drag.translation.height)
    }

    /// The order as it looks while dragging, with the others moved aside.
    private var ids: [String] {
        var ids = photos.map(\.id)
        if let drag, let target, let from = ids.firstIndex(of: drag.id) { ids.insert(ids.remove(at: from), at: target) }
        return ids
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            row
            if !draft.fields.unused.isEmpty { unused }
        }
    }

    /// The photos Maggie left out of a new item, out of the way until they're asked for. They're deleted once it's saved.
    @ViewBuilder private var unused: some View {
        let photos = draft.fields.unused
        Button { showsUnused.toggle() } label: {
            Text("\(showsUnused ? "Hide" : "Show") \(photos.count) unused photo\(photos.count == 1 ? "" : "s")")
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.inkSoft)
                .contentShape(.rect)
        }
        .quiet()
        if showsUnused {
            ScrollView(.horizontal) {
                HStack(spacing: Theme.Space.m) {
                    ForEach(Array(photos.enumerated()), id: \.element.id) { index, photo in
                        Button { draft.use(photo, undo: undo) } label: {
                            PhotoTile(file: photo.file, isSelected: false, back: Theme.Colors.photoBack)
                        }
                        .quiet()
                        .help("Add this photo")
                        .accessibilityLabel("Add unused photo \(index + 1)")
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var row: some View {
        let ids = ids
        let uploadPlace = places.origin(photos.count + (hasCoverTile ? 1 : 0))
        return ZStack(alignment: .topLeading) {
            Color.clear.frame(height: places.height(photos.count + (hasCoverTile ? 2 : 1)))
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            ForEach(Array((width > 0 ? photos : []).enumerated()), id: \.element.id) { index, photo in
                let isLifted = drag?.id == photo.id && drag?.isLifted == true
                let place = isLifted ? position(of: drag!) : places.origin(ids.firstIndex(of: photo.id) ?? index)
                tile(photo, index)
                    .scaleEffect(isLifted ? Movement.liftedScale(reduceMotion: reduceMotion) : 1)
                    .opacity(isLifted ? 0.9 : 1)
                    .offset(x: place.x, y: place.y)
                    .zIndex(isLifted ? 1 : 0)
                    // The dragged photo follows the pointer exactly. Only the others glide, and only when the order changes.
                    .animation(isLifted ? nil : Movement.photosMakingRoom(reduceMotion: reduceMotion), value: ids)
            }
            if hasCoverTile {
                CoverTile(isWorking: draft.isCreatingCover, problem: draft.coverProblem?.coverMessage) {
                    let task = draft.createCover(undo: undo)
                    Task { if let new = await task?.value { present(new) } }
                } stop: { draft.stopCreatingCover() }
                .offset(x: places.origin(photos.count).x, y: places.origin(photos.count).y)
            }
            uploadTile.offset(x: uploadPlace.x, y: uploadPlace.y)
        }
        .task(id: "\(photos.first?.shown ?? "") \(ImageCache.arrivals.count)") {
            guard let first = photos.first?.shown, await PhotoCleaner.isClear(file: first) != nil else { return }
            looked = first
        }
        .coordinateSpace(.named("photos"))
    }

    private func tile(_ photo: ItemDraft.Photo, _ index: Int) -> some View {
        let isWorking = draft.isRemovingBackground(of: photo)
        return Button { if !hasJustDragged { preview(photo.file) } } label: {
            PhotoTile(file: photo.shown, isSelected: photo.file == shown, back: Theme.Colors.photoBack).opacity(isWorking ? Theme.Size.workingOpacity : 1)
        }
        .quiet()
        .simultaneousGesture(moving(photo, index))
        .photoMenu(photo.shown, name: draft.fields.name) {
            if index > 0 { Button("Make main photo") { makeMain(photo) } }
            if index > 0 { Button("Move left") { draft.move(photo, to: index - 1, undo: undo) } }
            if index < photos.count - 1 { Button("Move right") { draft.move(photo, to: index + 1, undo: undo) } }
            if photo.cutout != nil { Button(photo.showsOriginal ? "Remove background" : "Use original photo") { draft.toggleOriginal(photo, undo: undo) } }
            Button("Remove photo") { draft.remove(photo, undo: undo) }
        }
        .problemOutline(draft.photoProblems[photo.id]?.message)
        .accessibilityLabel(index == 0 ? "Photo 1, main" : "Photo \(index + 1)")
        .accessibilityAddTraits(photo.file == shown ? .isSelected : [])
        .accessibilityActions {
            if index > 0 { Button("Make main photo") { makeMain(photo) } }
            if index > 0 { Button("Move left") { draft.move(photo, to: index - 1, undo: undo) } }
            if index < photos.count - 1 { Button("Move right") { draft.move(photo, to: index + 1, undo: undo) } }
        }
        .overlay(alignment: .topTrailing) {
            Button { if isWorking { draft.stopRemovingBackground(of: photo) } else { draft.remove(photo, undo: undo) } } label: {
                PhotoMark(file: photo.shown, isDimmed: isWorking)
            }
            .quiet()
            .help(isWorking ? "Stop removing the background" : "Remove photo")
            .accessibilityLabel(isWorking ? "Stop removing the background" : "Remove photo \(index + 1)")
        }
        .overlay(alignment: .topLeading) {
            // Not until the shop's photos are all in and sorted, or while a cutout is already showing.
            if !draft.waiting.contains(.photos), photo.shown == photo.file {
                BackgroundMark(isWorking ? .working : photo.earlier.isEmpty ? .ready : .done, file: photo.shown) {
                    let task = draft.removeBackground(of: photo, undo: undo)
                    Task { if let new = await task?.value { present(new) } }
                } bringBack: {
                    if let old = draft.bringBack(photo, undo: undo) { present(old) }
                }
                .accessibilityValue("Photo \(index + 1)")
            }
        }
    }

    private func makeMain(_ photo: ItemDraft.Photo) {
        draft.move(photo, to: 0, undo: undo)
        preview(nil)
    }

    /// Holding a photo lifts it. So does dragging it straight away.
    private func moving(_ photo: ItemDraft.Photo, _ index: Int) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("photos"))
            .onChanged { value in
                if drag?.id != photo.id {
                    let new = Drag(id: photo.id, start: index)
                    drag = new
                    Task {
                        try? await Task.sleep(for: .milliseconds(350))
                        if drag?.id == new.id, photos.count > 1 { lift() }
                    }
                }
                drag?.translation = value.translation
                if hypot(value.translation.width, value.translation.height) > 5, photos.count > 1 { lift() }
            }
            .onEnded { _ in
                if let target {
                    draft.move(photo, to: target, undo: undo)
                    hasJustDragged = true
                    Task {
                        try? await Task.sleep(for: .milliseconds(100))
                        hasJustDragged = false
                    }
                }
                drag = nil
            }
    }

    private func lift() {
        guard drag?.isLifted == false else { return }
        withAnimation(Movement.photoLifting(reduceMotion: reduceMotion)) { drag?.isLifted = true }
    }

    private var uploadTile: some View {
        Button(action: upload) {
            Text("Upload").font(Theme.Fonts.caption)
                .frame(width: Theme.Size.photoTile.width, height: Theme.Size.photoTile.height)
                .overlay {
                    Rectangle().strokeBorder(isDropTarget ? Theme.Colors.ink : Theme.Colors.edge,
                                             style: Theme.Size.dashed)
                }
                .contentShape(.rect)
        }
        .quiet()
        .help("Choose an image, or drop one anywhere on this side")
    }
}
