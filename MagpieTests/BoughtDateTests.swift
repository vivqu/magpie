import Foundation
import Testing
@testable import Magpie

@Suite struct BoughtDateTests {
    private func calendar(firstWeekday: Int) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, in calendar: Calendar) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: year, month: month, day: day)))
    }

    /// January 2027 starts on a Friday.
    @Test(arguments: [(1, 27, "Su"), (2, 28, "Mo")]) func aMonthStartsOnTheRightWeekday(firstWeekday: Int, first: Int, name: String) throws {
        let calendar = calendar(firstWeekday: firstWeekday)
        let month = MonthDays(around: try date(2027, 1, 20, in: calendar), calendar: calendar)
        #expect(month.days.count == 42 && month.weekdays.map(\.short).first == name)
        #expect(month.days[0] == (try date(2026, 12, first, in: calendar)))
        #expect(month.days.filter(month.contains).map { calendar.component(.day, from: $0) } == Array(1...31))
    }

    /// The clocks change on 28 March 2027 in London.
    @Test func everyDayIsThereOnceWhenTheClocksChange() throws {
        let calendar = calendar(firstWeekday: 1)
        let month = MonthDays(around: try date(2027, 1, 31, in: calendar), calendar: calendar).moved(by: 2)
        #expect(month.month == (try date(2027, 3, 1, in: calendar)))
        #expect(month.days.allSatisfy { calendar.startOfDay(for: $0) == $0 } && Set(month.days).count == 42)
        #expect(month.moved(by: -3).month == (try date(2026, 12, 1, in: calendar)))
    }

    @Test func theArrowKeysStopAtToday() throws {
        let calendar = calendar(firstWeekday: 1)
        let (today, first) = (try date(2027, 1, 2, in: calendar), try date(2027, 1, 1, in: calendar))
        #expect(MonthDays.step(first, by: -7, today: today, calendar: calendar) == (try date(2026, 12, 25, in: calendar)))
        #expect(MonthDays.step(first, by: 7, today: today, calendar: calendar) == today)
    }
}
