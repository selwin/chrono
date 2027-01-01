import Foundation

/// The events to show at one moment, by day, and which of them matter most.
struct EventList {
    /// One event, or the copies of an all-day event, such as a birthday that is in several accounts.
    struct Row: Identifiable {
        /// The copy to open, reply to and delete: one you can delete, or else the first.
        let event: CalendarEvent
        /// The address of each account that has it.
        let calendars: [String]
        let id: String
        private let keys: Set<String>

        /// `copies` must not be empty. Everything is read here, because reading a copy after it is removed crashes.
        fileprivate init(_ copies: [CalendarEvent]) {
            event = copies.first(where: \.canDelete) ?? copies[0]
            calendars = copies.compactMap(\.account?.email).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
            id = event.key
            keys = Set(copies.map(\.key))
        }

        fileprivate func contains(_ key: String?) -> Bool { key.map(keys.contains) == true }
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
    let upNext: CalendarEvent?

    /// `events` must be in the order of `CalendarEvent.bySoonest`.
    init(
        _ events: [CalendarEvent], deletingKeys: Set<String> = [], pendingReplies: [String: PendingReply] = [:],
        now: Date, timeZone: TimeZone
    ) {
        let calendar = Calendar.gregorian(in: timeZone)
        let today = calendar.startOfDay(for: now)
        var listed: [CalendarEvent] = []
        // Cancelled meetings that Google returned without a time have no day.
        var eventsByDay: [Date?: [CalendarEvent]] = [:]
        for event in events {
            let end = event.endDate(in: timeZone)
            guard CalendarEvent.isListed(endingAt: end, at: now) else { continue }
            listed.append(event)
            let day = event.startDate(in: timeZone).map { start in
                // One that is still running is shown today, not above it on the day it began.
                let isRunning = event.isAllDay && start < today && end.map { $0 > now } == true
                return isRunning ? today : calendar.startOfDay(for: start)
            }
            eventsByDay[day, default: []].append(event)
        }

        let days = eventsByDay.sorted { ($0.key ?? .distantFuture) < ($1.key ?? .distantFuture) }.map { day, events in
            DaySection(
                id: day, heading: day?.relativeDayText(at: now, in: timeZone) ?? "No date",
                // Not left to the order of `events`, because all-day events from older versions have a time in it.
                rows: Self.rows(for: events.filter(\.isAllDay)) + events.filter { !$0.isAllDay }.map { Row([$0]) })
        }
        let firstCurrentDay = days.firstIndex { day in
            guard let start = day.id else { return true }
            return start >= today
        }
        pastDays = Array(days[..<(firstCurrentDay ?? 0)])
        currentDays = Array(days[(firstCurrentDay ?? 0)...])
        rows = days.flatMap(\.rows)
        upNext = listed.first { event in
            guard event.kind ?? .meeting == .meeting, !event.isAllDay, event.start != nil, let end = event.end else {
                return false
            }
            return end > now && event.state != .cancelled && !deletingKeys.contains(event.key)
                && !event.isDeclined(pending: event.pendingResponse(in: pendingReplies))
        }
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

    /// The row to select. Falls back to Up next, then to where the list opens, when `key` is nil or its event is gone.
    func selection(keeping key: String?) -> Row? {
        rows.first { $0.contains(key) } ?? rows.first { $0.contains(upNext?.key) } ?? currentDays.first?.rows.first
    }

    /// The meeting `offset` places from the selected one, stopping at both ends.
    func selection(movedBy offset: Int, from key: String?) -> Row? {
        guard let index = rows.firstIndex(where: { $0.contains(key) }) else { return selection(keeping: nil) }
        return rows[min(max(index + offset, 0), rows.count - 1)]
    }
}
