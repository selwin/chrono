import Foundation

/// What a sentence says about when its event is. Nil means it doesn't say.
struct EventDetails: Equatable, Sendable {
    /// Year, month and day.
    var day: DateComponents?
    /// Hour and minute.
    var time: DateComponents?
    var length: EventDraft.Length?
    var timeZone: TimeZone?
}

extension EventDraft {
    /// Applies changed details. When a detail disappears, clears it only if the user hasn't changed it.
    mutating func apply(_ new: EventDetails, replacing old: EventDetails) {
        let before = self
        update(\.day, from: old.day, to: new.day)
        update(\.time, from: old.time, to: new.time)
        // A typed range stays at its times on the clock instead.
        if isEndPicked, (day, time) != (before.day, before.time) { length = before.elapsedLength }
        let blank = EventDraft()
        // Not compared with the old length, because a picked end can be equal to it, and moving the start changes it.
        if new.length != old.length, new.length != nil || !isEndPicked {
            length = new.length ?? blank.length
            isEndPicked = false
        }
        update(\.timeZone, from: old.timeZone, to: new.timeZone, default: blank.timeZone)
    }

    private mutating func update(
        _ field: WritableKeyPath<EventDraft, DateComponents?>, from old: DateComponents?, to new: DateComponents?
    ) {
        if new != old, new != nil || self[keyPath: field] == old { self[keyPath: field] = new }
    }

    private mutating func update<Value: Equatable>(
        _ field: WritableKeyPath<EventDraft, Value>, from old: Value?, to new: Value?, default: Value
    ) {
        if new != old, new != nil || self[keyPath: field] == old { self[keyPath: field] = new ?? `default` }
    }
}
