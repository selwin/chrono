import Foundation

/// How the Holidays list shows a holiday. Days are read and written in GMT, so that none moves to another day.
extension HolidayList.Row {
    /// "Fri 1", or "7 - 8" for several days.
    func dayText(locale: Locale = .current) -> String {
        guard firstDay == lastDay else { return "\(Self.number(firstDay)) - \(Self.number(lastDay))" }
        return "\(Self.text(firstDay, Self.style(locale).weekday(.abbreviated))) \(Self.number(firstDay))"
    }

    /// "Up next, today", "Up next, tomorrow" or "Up next, in 4 days".
    func upNextText(today: String) -> String {
        let days = Self.date(firstDay).days(after: Self.date(today), in: .gmt)
        // Less than 0 if it is already running.
        return days <= 0 ? "Up next, today" : days == 1 ? "Up next, tomorrow" : "Up next, in \(days) days"
    }

    /// In the region's order, such as "Friday, 1 Jan", or "Sat 6 - Mon 8 Feb" for several days.
    func dateText(locale: Locale = .current) -> String {
        guard firstDay != lastDay else { return Self.date(firstDay).dayText(in: .gmt, locale: locale) }
        let style = Date.IntervalFormatStyle(locale: locale, calendar: .gregorian(in: .gmt), timeZone: .gmt)
            .weekday(.abbreviated).day().month(.abbreviated)
        // It puts narrow spaces around a longer dash.
        return style.format(Self.date(firstDay)..<Self.date(lastDay)).replacing(/\s*–\s*/, with: " - ")
    }

    /// Nil if only one country is chosen, because every holiday is then in that one.
    func countryText(chosenCount: Int) -> String? {
        if chosenCount < 2 { return nil }
        return countries.count == 1 ? countries[0].name : "\(countries.count) countries"
    }

    /// Such as "Indonesia and Singapore".
    var countryNames: String {
        // British English has no comma before "and".
        countries.map(\.name).formatted(.list(type: .and).locale(Locale(identifier: "en_GB")))
    }

    /// For VoiceOver, such as "Friday, 1 January, New Year's Day, Indonesia and Singapore".
    func spokenText(chosenCount: Int, locale: Locale = .current) -> String {
        let style = Self.style(locale).weekday(.wide).day().month(.wide)
        let days = [firstDay, lastDay].map { Self.text($0, style) }
        let when = firstDay == lastDay ? days[0] : "\(days[0]) to \(days[1])"
        return [when, title, chosenCount < 2 ? nil : countryNames].compactMap(\.self).joined(separator: ", ")
    }

    /// Saved days are always valid, so the fallback is never shown.
    private static func date(_ day: String) -> Date { PlainDay.startOfDay(day, in: .gmt) ?? .distantPast }

    /// Without the 0 of "01".
    private static func number(_ day: String) -> String { String(day.suffix(2).drop { $0 == "0" }) }

    private static func text(_ day: String, _ style: Date.FormatStyle) -> String { date(day).formatted(style) }

    private static func style(_ locale: Locale) -> Date.FormatStyle {
        Date.FormatStyle(locale: locale, calendar: .gregorian(in: .gmt), timeZone: .gmt)
    }
}

extension HolidayList.Month {
    /// Such as "Jan 2027".
    func heading(locale: Locale = .current) -> String {
        guard let date = PlainDay.startOfDay("\(id)-01", in: .gmt) else { return id }
        return date.formatted(
            Date.FormatStyle(locale: locale, calendar: .gregorian(in: .gmt), timeZone: .gmt)
                .month(.abbreviated).year())
    }
}
