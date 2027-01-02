import SwiftUI

/// The day something was bought. It's stored as midnight UTC, like the days in a CSV file, so it's the same day wherever
/// the Mac is.
enum BoughtDay {
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private static func move(_ date: Date, from: Calendar, to: Calendar) -> Date {
        to.date(from: from.dateComponents([.year, .month, .day], from: date)) ?? date
    }

    private static func local(_ zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    /// From the day a picker shows.
    static func stored(_ picked: Date, in zone: TimeZone = .current) -> Date { move(picked, from: local(zone), to: utc) }
    /// For a picker to show.
    static func shown(_ stored: Date, in zone: TimeZone = .current) -> Date { move(stored, from: utc, to: local(zone)) }

    /// "1 January 2027"
    static func text(_ stored: Date) -> String {
        var style = Date.FormatStyle(locale: Locale(identifier: "en_GB")).day().month(.wide).year()
        style.timeZone = .gmt
        return stored.formatted(style)
    }

    /// "2027"
    static func year(_ stored: Date) -> String { String(utc.component(.year, from: stored)) }
}

/// A day that can be left empty. Clicking it opens a calendar, where it can be typed too.
struct BoughtDateField: View {
    @Binding var date: Date?
    @Binding var isOpen: Bool

    var body: some View {
        Button { isOpen = true } label: {
            Text(date.map(BoughtDay.text) ?? "When did you buy it?")
                .foregroundStyle(date == nil ? Theme.Colors.inkSoft : Theme.Colors.ink)
                .contentShape(.rect)
        }
        .quiet()
        .accessibilityLabel("Bought")
        .accessibilityValue(date.map(BoughtDay.text) ?? "No date")
        .popover(isPresented: $isOpen, arrowEdge: .bottom) { picker }
    }

    /// Opening it changes nothing. A day is only kept once one is picked, or with Done.
    private var picker: some View {
        let day = Binding { date.map { BoughtDay.shown($0) } ?? .now } set: { date = BoughtDay.stored($0) }
        return VStack(alignment: .leading, spacing: Theme.Space.m) {
            DatePicker("Bought", selection: day, in: ...Date.now, displayedComponents: .date).datePickerStyle(.field)
            MonthCalendar(day: day)
            HStack {
                if date != nil {
                    Button("No date") {
                        date = nil
                        isOpen = false
                    }
                    .quiet()
                }
                Spacer()
                Button("Done") {
                    if date == nil { date = BoughtDay.stored(.now) }
                    isOpen = false
                }
                .quiet()
            }
            .font(Theme.Fonts.body)
        }
        .labelsHidden()
        .foregroundStyle(Theme.Colors.ink)
        .padding(Theme.Space.l)
    }
}

/// The days a calendar shows for one month: six weeks, so its height is the same for every month.
struct MonthDays {
    /// Midnight on the first.
    let month: Date
    let days: [Date]
    private let calendar: Calendar

    init(around date: Date, calendar: Calendar = .current) {
        let first = calendar.dateInterval(of: .month, for: date)?.start ?? date
        let before = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        (month, self.calendar) = (first, calendar)
        days = (0..<42).map { calendar.date(byAdding: .day, value: $0 - before, to: first) ?? first }
    }

    func contains(_ day: Date) -> Bool { calendar.isDate(day, equalTo: month, toGranularity: .month) }
    func moved(by months: Int) -> MonthDays { MonthDays(around: calendar.date(byAdding: .month, value: months, to: month) ?? month, calendar: calendar) }

    /// "Su", "Mo" and so on, from the day weeks start on.
    var weekdays: [(short: String, full: String)] {
        (0..<7).map {
            let index = ($0 + calendar.firstWeekday - 1) % 7
            return (String(calendar.shortWeekdaySymbols[index].prefix(2)), calendar.weekdaySymbols[index])
        }
    }

    /// For the arrow keys. Days after today can't be picked.
    static func step(_ day: Date, by days: Int, today: Date = .now, calendar: Calendar = .current) -> Date {
        min(calendar.date(byAdding: .day, value: days, to: day) ?? day, today)
    }
}

/// A month to pick a day from, up to today. Apple's comes in one small size, and its text can't be styled.
struct MonthCalendar: View {
    @Binding var day: Date
    @State private var shown: MonthDays
    @FocusState private var hasKeyboard: Bool

    init(day: Binding<Date>) {
        _day = day
        _shown = State(initialValue: MonthDays(around: day.wrappedValue))
    }

    var body: some View {
        VStack(spacing: Theme.Space.xs) {
            header
            VStack(spacing: 0) {
                week(0..<7) { index in
                    let name = shown.weekdays[index]
                    Text(name.short).foregroundStyle(Theme.Colors.inkSoft).accessibilityLabel(name.full)
                }
                RowLine()
                ForEach(0..<6, id: \.self) { row in
                    week(row * 7..<row * 7 + 7) { cell(shown.days[$0]) }
                }
            }
            .font(Theme.Fonts.calendar)
            .overlay {
                if hasKeyboard {
                    Rectangle().strokeBorder(Theme.Colors.ink, lineWidth: Theme.Size.outline).padding(-2 * Theme.Size.outline)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .focusable()
            .focused($hasKeyboard)
            .focusEffectDisabled()
            .onKeyPress(.leftArrow) { step(-1) }
            .onKeyPress(.rightArrow) { step(1) }
            .onKeyPress(.upArrow) { step(-7) }
            .onKeyPress(.downArrow) { step(7) }
        }
        .frame(width: Theme.Size.calendarDay.width * 7)
        // The day can be typed too.
        .onChange(of: Calendar.current.startOfDay(for: day)) { _, new in shown = MonthDays(around: new) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Bought")
    }

    private var header: some View {
        HStack(spacing: 0) {
            Text(shown.month, format: .dateTime.month(.abbreviated).year()).font(Theme.Fonts.bodyStrong).accessibilityAddTraits(.isHeader)
            Spacer()
            arrow("arrowtriangle.left.fill", "Previous month") { shown = shown.moved(by: -1) }
            arrow("circle.fill", "This month") { shown = MonthDays(around: .now) }
            arrow("arrowtriangle.right.fill", "Next month") { shown = shown.moved(by: 1) }
                .disabled(shown.month >= MonthDays(around: .now).month)
                .opacity(shown.month >= MonthDays(around: .now).month ? Theme.Size.futureOpacity : 1)
        }
        .padding(.leading, Theme.Space.xs)
    }

    private func arrow(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(Theme.Fonts.calendarArrow).foregroundStyle(Theme.Colors.inkSoft)
                .frame(width: Theme.Size.calendarDay.width, height: Theme.Size.calendarDay.height)
        }
        .quiet()
        .accessibilityLabel(label)
    }

    private func week(_ range: Range<Int>, @ViewBuilder content: @escaping (Int) -> some View) -> some View {
        HStack(spacing: 0) {
            ForEach(range, id: \.self) { content($0).frame(width: Theme.Size.calendarDay.width, height: Theme.Size.calendarDay.height) }
        }
    }

    private func cell(_ date: Date) -> some View {
        let calendar = Calendar.current
        let (isPicked, isToday) = (calendar.isDate(date, inSameDayAs: day), calendar.isDateInToday(date))
        return Button { day = date } label: {
            Text(String(calendar.component(.day, from: date)))
                .fontWeight(isToday ? .semibold : .regular)
                .foregroundStyle(shown.contains(date) ? Theme.Colors.ink : Theme.Colors.inkSoft)
                .opacity(date > .now ? Theme.Size.futureOpacity : 1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { if isPicked { Rectangle().fill(Theme.Colors.line) } }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .focusable(false)
        .disabled(date > .now)
        .accessibilityLabel(Text(date, format: .dateTime.weekday(.wide).day().month(.wide).year()))
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }

    private func step(_ days: Int) -> KeyPress.Result {
        day = MonthDays.step(day, by: days)
        return .handled
    }
}
