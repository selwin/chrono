import Foundation

/// The events to show at one moment, by day, and which of them matter most.
struct EventList {
    struct DaySection: Identifiable {
        /// The start of the day, or nil for cancelled meetings that Google returned without a time.
        let id: Date?
        let heading: String
        let events: [CalendarEvent]
    }

    /// Days before today. Empty if there is nothing after them, so the list never opens on nothing.
    let pastDays: [DaySection]
    /// Where the list opens: today, or the next day with meetings.
    let currentDays: [DaySection]
    /// In the order they are shown.
    let events: [CalendarEvent]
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
                events: events.filter(\.isAllDay) + events.filter { !$0.isAllDay })
        }
        let firstCurrentDay = days.firstIndex { day in
            guard let start = day.id else { return true }
            return start >= today
        }
        pastDays = Array(days[..<(firstCurrentDay ?? 0)])
        currentDays = Array(days[(firstCurrentDay ?? 0)...])
        self.events = days.flatMap(\.events)
        upNext = listed.first { event in
            guard event.kind ?? .meeting == .meeting, !event.isAllDay, event.start != nil, let end = event.end else {
                return false
            }
            return end > now && event.state != .cancelled && !deletingKeys.contains(event.key)
                && !event.isDeclined(pending: event.pendingResponse(in: pendingReplies))
        }
    }

    /// The event to select. Falls back to Up next, then to where the list opens, when `key` is nil or its event is gone.
    func selection(keeping key: String?) -> CalendarEvent? {
        events.first { $0.key == key } ?? upNext ?? currentDays.first?.events.first
    }

    /// The meeting `offset` places from the selected one, stopping at both ends.
    func selection(movedBy offset: Int, from key: String?) -> CalendarEvent? {
        guard let index = events.firstIndex(where: { $0.key == key }) else { return selection(keeping: nil) }
        return events[min(max(index + offset, 0), events.count - 1)]
    }
}
