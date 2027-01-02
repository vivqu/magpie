import AppKit
import SwiftUI
import Testing
@testable import Magpie

@MainActor @Suite struct BoughtDateTests {
    private final class Picked { var days: [Date] = [] }

    private func find(in view: NSView) -> CalendarBox? { view as? CalendarBox ?? view.subviews.lazy.compactMap(find).first }

    @Test func theLargerCalendarTakesClicksAllOverAndKeepsThePickedDay() async throws {
        let calendar = Calendar.current
        let start = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 18)))
        let picked = Picked()
        let host = NSHostingView(rootView: LargeCalendar(day: Binding { picked.days.last ?? start } set: { picked.days.append($0) }))
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        for _ in 0..<100 where find(in: host) == nil { try await Task.sleep(for: .milliseconds(50)) }
        let box = try #require(find(in: host))
        let date = box.calendar
        #expect(calendar.isDate(date.dateValue, inSameDayAs: start))

        // It fills the larger box, so a click near any corner is the calendar's.
        let shown = date.convert(date.bounds, to: nil)
        #expect(abs(shown.width - date.frame.width * Theme.Size.calendarScale) < 1 && abs(shown.height - date.frame.height * Theme.Size.calendarScale) < 1)
        for (x, y) in [(shown.minX + 4, shown.minY + 4), (shown.maxX - 4, shown.maxY - 4)] {
            #expect(host.hitTest(NSPoint(x: x, y: y)) === date)
        }

        // A click on the day that's already showing counts too. It's how today is picked when there's no date yet.
        date.sendAction(date.action, to: date.target)
        #expect(picked.days == [start])
        let day = try #require(calendar.date(from: DateComponents(year: 2026, month: 2, day: 3)))
        date.dateValue = day
        date.sendAction(date.action, to: date.target)
        #expect(picked.days == [start, day])
    }
}
