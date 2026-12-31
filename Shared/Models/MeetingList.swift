import Foundation

/// The meetings to show at one moment, by day, and which of them matter most.
struct MeetingList {
    struct Day: Identifiable {
        /// Midnight, or nil for cancelled meetings that Google returned without a time.
        let id: Date?
        let heading: String
        let events: [CalendarEvent]
    }

    /// Days before today. Empty if there is nothing after them, so the list never opens on nothing.
    let pastDays: [Day]
    /// Where the list opens: today, or the next day with meetings.
    let currentDays: [Day]
    /// In the order they are shown.
    let events: [CalendarEvent]
    /// The soonest meeting that hasn't ended, unless it is cancelled, declined or being deleted.
    let upNext: CalendarEvent?

    /// `events` must be soonest first.
    init(
        _ events: [CalendarEvent], deletingKeys: Set<String> = [], pendingReplies: [String: PendingReply] = [:],
        now: Date, timeZone: TimeZone
    ) {
        let calendar = Calendar.gregorian(in: timeZone)
        let today = calendar.startOfDay(for: now)
        let listed = events.filter { $0.isListed(at: now) }
        let dated = Dictionary(grouping: listed.filter { $0.start != nil }) { event in
            event.start.map(calendar.startOfDay)
        }
        let undated = listed.filter { $0.start == nil }

        var days = dated.keys.compactMap(\.self).sorted().map { day in
            Day(id: day, heading: day.relativeDayText(at: now, in: timeZone), events: dated[day] ?? [])
        }
        if !undated.isEmpty { days.append(Day(id: nil, heading: "No date", events: undated)) }
        let firstCurrentDay = days.firstIndex { day in
            guard let midnight = day.id else { return true }
            return midnight >= today
        }
        pastDays = Array(days[..<(firstCurrentDay ?? 0)])
        currentDays = Array(days[(firstCurrentDay ?? 0)...])
        self.events = days.flatMap(\.events)
        upNext = listed.first { event in
            guard event.start != nil, let end = event.end else { return false }
            return end > now && event.state != .cancelled && !deletingKeys.contains(event.key)
                && !event.isDeclined(pending: event.pendingResponse(in: pendingReplies))
        }
    }

    /// The meeting to select. Falls back to Up next when `key` is nil or its meeting is gone.
    func selection(keeping key: String?) -> CalendarEvent? {
        events.first { $0.key == key } ?? upNext ?? events.first
    }

    /// The meeting `offset` places from the selected one, stopping at both ends.
    func selection(movedBy offset: Int, from key: String?) -> CalendarEvent? {
        guard let index = events.firstIndex(where: { $0.key == key }) else { return selection(keeping: nil) }
        return events[min(max(index + offset, 0), events.count - 1)]
    }
}
