import Foundation

/// What a title says about its event. Nil means it doesn't say.
struct EventDetails: Equatable, Sendable {
    /// Year, month and day.
    var day: DateComponents?
    /// Hour and minute.
    var time: DateComponents?
    var length: EventDraft.Length?
    var timeZone: TimeZone?
}

extension EventDraft {
    /// Applies changed title details. When a detail disappears, clears it only if the draft still holds the
    /// previous parsed value.
    mutating func apply(_ new: EventDetails, replacing old: EventDetails) {
        update(\.day, from: old.day, to: new.day)
        update(\.time, from: old.time, to: new.time)
        let blank = EventDraft()
        update(\.length, from: old.length, to: new.length, default: blank.length)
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
