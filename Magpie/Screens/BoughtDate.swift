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
    let prompt: String
    @Binding var isOpen: Bool

    var body: some View {
        Button { isOpen = true } label: {
            Text(date.map(BoughtDay.text) ?? prompt)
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
            DatePicker("Bought", selection: day, in: ...Date.now, displayedComponents: .date).datePickerStyle(.graphical)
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
