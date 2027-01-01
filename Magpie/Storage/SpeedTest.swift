#if DEBUG
import AppKit
import SwiftData
import SwiftUI

/// Tools for measuring speed, used from the command line only.
/// `-MakeItems 2000` fills an empty collection folder with made-up items and pictures.
/// `-Measure <results file>` times opening, then scrolls the first screen from top to bottom. Add `-StartOn saved` or `-StartOn collection` for those.
@MainActor
enum SpeedTest {
    private static let arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
    static var itemsToMake: Int { Storage.otherFolder == nil ? 0 : Int(arguments["MakeItems"] as? String ?? "") ?? 0 }
    static var results: String? { arguments["Measure"] as? String }
    static var startsOn: MainWindow.Screen? {
        switch arguments["StartOn"] as? String {
        case "saved": .saved
        case "collection": .collection
        default: nil
        }
    }

    static func makeItems(_ count: Int, in context: ModelContext) async throws {
        let shapes = [(427, 640), (480, 640), (512, 640), (640, 640), (640, 640), (640, 427)]
        for start in stride(from: 0, to: count, by: 100) {
            let files = await withTaskGroup(of: (Int, String?).self) { group in
                for index in start..<min(start + 100, count) {
                    group.addTask { (index, try? ImageFiles.shared.save(picture(shapes[index % shapes.count], seed: index))) }
                }
                var made: [Int: String] = [:]
                for await (index, file) in group { made[index] = file }
                return made
            }
            for (index, file) in files.sorted(by: { $0.key < $1.key }) {
                let item = Item(catalogID: "made-up-\(index)", position: index, name: "Made-up thing \(index)", brand: "Brand \(index % 90)",
                                category: ["Clothes", "Home", "Jewelry", "Beauty"][index % 4], type: "Things")
                context.insert(item)
                item.price = Price(.init(originalAmount: Decimal(index % 700 + 5), originalCurrency: "USD", usd: Decimal(index % 700 + 5)))
                item.images.append(ItemImage(originalFile: file, order: 0))
            }
            try context.save()
        }
    }

    /// Random dots, so the file is about as heavy as a real photo.
    private nonisolated static func picture(_ size: (Int, Int), seed: Int) -> Data {
        let context = CGContext(data: nil, width: size.0, height: size.1, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        var random = SystemRandomNumberGenerator()
        for _ in 0..<900 {
            context.setFillColor(CGColor(srgbRed: .random(in: 0.4...1, using: &random), green: .random(in: 0.4...1, using: &random), blue: .random(in: 0.4...1, using: &random), alpha: 1))
            let side = Double.random(in: 10...90, using: &random)
            context.fillEllipse(in: CGRect(x: .random(in: 0...Double(size.0)) - side / 2, y: .random(in: 0...Double(size.1)) - side / 2, width: side, height: side))
        }
        return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .jpeg, properties: [.compressionFactor: 0.85])!
    }

    /// Seconds since the app was started.
    static var sinceLaunch: Double {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        sysctl(&name, 4, &info, &size, nil, 0)
        let start = info.kp_proc.p_starttime
        return Date.now.timeIntervalSince1970 - Double(start.tv_sec) - Double(start.tv_usec) / 1_000_000
    }

    private static var isStarted = false
    private static var scroller: Scroller?

    static func ready(at seconds: Double) {
        guard let results, !isStarted else { return }
        isStarted = true
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard let window = NSApp.windows.first(where: { $0.contentView != nil && $0.title == "Magpie" }),
                  let scroll = scrollViews(in: window.contentView!).max(by: { $0.frame.width < $1.frame.width }) else {
                try? "ready \(seconds), nothing to scroll".write(toFile: results, atomically: true, encoding: .utf8)
                return NSApp.terminate(nil)
            }
            scroller = Scroller(scroll) { frames in
                let sorted = frames.sorted()
                let late = frames.count { $0 > 1.5 * sorted[sorted.count / 2] }
                let text = String(format: "ready %.2f s, height %.0f, %d frames, typical %.1f ms, 99th %.1f ms, worst %.1f ms, late %d, over 50 ms %d, memory %.0f MB",
                                  seconds, scroll.documentView?.frame.height ?? 0, frames.count, sorted[sorted.count / 2] * 1000,
                                  sorted[sorted.count * 99 / 100] * 1000, sorted.last! * 1000, late, frames.count { $0 > 0.05 }, memory())
                try? text.write(toFile: results, atomically: true, encoding: .utf8)
                NSApp.terminate(nil)
            }
        }
    }

    private static func scrollViews(in view: NSView) -> [NSScrollView] {
        (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(scrollViews)
    }

    private static func memory() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        _ = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return Double(info.phys_footprint) / 1_000_000
    }

    /// Moves a fixed distance on every frame and notes how long each frame took. Stops after 12 seconds.
    @MainActor private final class Scroller: NSObject {
        let view: NSScrollView
        let done: ([Double]) -> Void
        var link: CADisplayLink?
        var last: Double?
        var frames: [Double] = []
        let start = Date.now

        init(_ view: NSScrollView, done: @escaping ([Double]) -> Void) {
            (self.view, self.done) = (view, done)
            super.init()
            link = view.displayLink(target: self, selector: #selector(step))
            link?.add(to: .main, forMode: .common)
        }

        @objc func step() {
            let now = CACurrentMediaTime()
            if let last { frames.append(now - last) }
            last = now
            let clip = view.contentView
            let bottom = (view.documentView?.frame.height ?? 0) - clip.bounds.height
            let next = clip.bounds.origin.y + 60
            guard next < bottom, Date.now.timeIntervalSince(start) < 12 else {
                link?.invalidate()
                return done(frames.isEmpty ? [0] : frames)
            }
            clip.scroll(to: CGPoint(x: 0, y: next))
            view.reflectScrolledClipView(clip)
        }
    }
}
#endif
