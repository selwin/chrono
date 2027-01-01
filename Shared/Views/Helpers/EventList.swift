import Foundation

/// The events to show at one moment, by day, and which of them matter most.
struct EventList {
    /// One event, or the copies of an all-day event, such as a birthday that is in several accounts.
    struct Row: Identifiable {
        /// The copy that opens when the row is clicked: one you can delete, or else the first.
        let event: CalendarEvent
        /// The address of each account that has it.
        let calendars: [String]
        let id: String
        private let copiesByKey: [String: CalendarEvent]

        /// `copies` must not be empty. Everything is read here, because reading a copy after it is removed crashes.
        fileprivate init(_ copies: [CalendarEvent]) {
            event = copies.first(where: \.canDelete) ?? copies[0]
            calendars = copies.compactMap(\.account?.email).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
            id = event.key
            copiesByKey = Dictionary(copies.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        }

        func contains(_ key: String?) -> Bool { key.map { copiesByKey[$0] != nil } == true }

        fileprivate func copy(_ key: String) -> CalendarEvent? { copiesByKey[key] }
    }

    /// The open event.
    struct Selection {
        /// Exactly the one that was opened, because replying and deleting work on it. Another copy can be its row's `event`.
        let event: CalendarEvent
        /// The address of each account that has it.
        let calendars: [String]
    }

    struct DaySection: Identifiable {
        /// The start of the day, or nil for cancelled meetings that Google returned without a time.
        let id: Date?
        let heading: String
        let rows: [Row]
    }

    /// Days before today. Empty if there is nothing after them, so the list never opens on nothing.
    let pastDays: [DaySection]
    /// Where the list opens: today, or the next day with meetings.
    let currentDays: [DaySection]
    /// In the order they are shown.
    let rows: [Row]
    /// The soonest meeting that hasn't ended, unless it is cancelled, declined or being deleted. Never an all-day one,
    /// or another kind of event, because those can run for days and would hide the next meeting to join.
    /// The same for every filter.
    let upNext: CalendarEvent?
    /// The rows without a filter, because the open event stays open when the list no longer shows it.
    private let allRows: [Row]
    /// The row to open when nothing is up next.
    private let firstCurrentRow: Row?

    /// `events` must be in the order of `CalendarEvent.bySoonest`.
    init(
        _ events: [CalendarEvent], filter: EventFilter = .all, deletingKeys: Set<String> = [],
        pendingReplies: [String: PendingReply] = [:], now: Date, timeZone: TimeZone
    ) {
        let listed = events.filter { CalendarEvent.isListed(endingAt: $0.endDate(in: timeZone), at: now) }
        let today = Calendar.gregorian(in: timeZone).startOfDay(for: now)
        let days = Self.days(of: listed, today: today, now: now, timeZone: timeZone)
        func sections(for filter: EventFilter) -> [DaySection] {
            days.compactMap { day, events in
                // Filtered before copies are grouped, because copies can be of different kinds.
                let events = filter == .all ? events : events.filter(filter.includes)
                if events.isEmpty { return nil }
                return DaySection(
                    id: day, heading: day?.relativeDayText(at: now, in: timeZone) ?? "No date",
                    // Not left to the order of `events`, because all-day events from older versions have a time in it.
                    rows: Self.rows(for: events.filter(\.isAllDay))
                        + events.filter { !$0.isAllDay }.map { Row([$0]) })
            }
        }
        func firstCurrentIndex(in sections: [DaySection]) -> Int {
            sections.firstIndex { $0.id.map { $0 >= today } ?? true } ?? 0
        }

        let all = sections(for: .all)
        let shown = filter == .all ? all : sections(for: filter)
        let opening = firstCurrentIndex(in: shown)
        pastDays = Array(shown[..<opening])
        currentDays = Array(shown[opening...])
        rows = shown.flatMap(\.rows)
        allRows = filter == .all ? rows : all.flatMap(\.rows)
        firstCurrentRow = all[firstCurrentIndex(in: all)...].first?.rows.first
        upNext = listed.first { event in
            guard event.kind ?? .meeting == .meeting, !event.isAllDay, event.start != nil, let end = event.end else {
                return false
            }
            return end > now && event.state != .cancelled && !deletingKeys.contains(event.key)
                && !event.isDeclined(pending: event.pendingResponse(in: pendingReplies))
        }
    }

    /// In date order.
    private static func days(
        of events: [CalendarEvent], today: Date, now: Date, timeZone: TimeZone
    ) -> [(day: Date?, events: [CalendarEvent])] {
        let calendar = Calendar.gregorian(in: timeZone)
        // Cancelled meetings that Google returned without a time have no day.
        let eventsByDay = Dictionary(grouping: events) { event -> Date? in
            event.startDate(in: timeZone).map { start in
                // One that is still running is shown today, not above it on the day it began.
                let isRunning =
                    event.isAllDay && start < today && event.endDate(in: timeZone).map { $0 > now } == true
                return isRunning ? today : calendar.startOfDay(for: start)
            }
        }
        return eventsByDay.sorted { ($0.key ?? .distantFuture) < ($1.key ?? .distantFuture) }
            .map { (day: $0.key, events: $0.value) }
    }

    /// Puts copies of the same all-day event in one row. Google gives the copies in different accounts no ID in common,
    /// so they are the same if the title and days are.
    private static func rows(for allDayEvents: [CalendarEvent]) -> [Row] {
        var groups: [[CalendarEvent]] = []
        var indexes: [[String]: Int] = [:]
        for event in allDayEvents {
            // A cancelled copy could hide one that is still on. Events from older versions have no days to compare.
            guard event.state != .cancelled, let firstDay = event.firstDay, let lastDay = event.lastDay else {
                groups.append([event])
                continue
            }
            let identity = [event.title.lowercased(), firstDay, lastDay]
            if let index = indexes[identity] {
                groups[index].append(event)
            } else {
                indexes[identity] = groups.count
                groups.append([event])
            }
        }
        return groups.map(Row.init)
    }

    /// The event to open, even if the filter hides it. Falls back to Up next, then to where the unfiltered list opens,
    /// when `key` is nil or its event is gone.
    func selection(keeping key: String?) -> Selection? {
        for key in [key, upNext?.key].compactMap(\.self) {
            for row in allRows {
                if let event = row.copy(key) { return Selection(event: event, calendars: row.calendars) }
            }
        }
        return firstCurrentRow.map { Selection(event: $0.event, calendars: $0.calendars) }
    }

    /// The row `offset` places from the selected one, stopping at both ends. If the filter hides the selected one, Up
    /// next or else where the list opens.
    func selection(movedBy offset: Int, from key: String?) -> Row? {
        guard let index = rows.firstIndex(where: { $0.contains(key) }) else {
            return rows.first { $0.contains(upNext?.key) } ?? currentDays.first?.rows.first
        }
        return rows[min(max(index + offset, 0), rows.count - 1)]
    }
}
