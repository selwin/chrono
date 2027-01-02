import Foundation
import SwiftData

extension ModelContext {
    func account(_ key: String) throws -> Account? {
        try fetch(FetchDescriptor(predicate: #Predicate { $0.key == key })).first
    }

    func event(_ key: String) throws -> CalendarEvent? {
        try fetch(FetchDescriptor(predicate: #Predicate { $0.key == key })).first
    }

    func contact(_ key: String) throws -> Contact? {
        try fetch(FetchDescriptor(predicate: #Predicate { $0.key == key })).first
    }

    func holidays(in regionCode: String) throws -> [PublicHoliday] {
        try fetch(FetchDescriptor(predicate: #Predicate { $0.regionCode == regionCode }))
    }

    /// Removes this address from the contacts and past invites of every account.
    func forgetGuest(_ email: String) throws {
        let normalizedEmail = email.lowercased()
        // Both are fetched before anything changes, because a failed fetch wouldn't undo the changes before it.
        let contacts = try fetch(FetchDescriptor<Contact>(predicate: #Predicate { $0.email == normalizedEmail }))
        // Filtered here, because a predicate can't look inside a saved array.
        let invites = try fetch(FetchDescriptor<PastInvite>()).filter { $0.guestEmails.contains(normalizedEmail) }
        for contact in contacts { delete(contact) }
        for invite in invites {
            invite.guestEmails.removeAll { $0 == normalizedEmail }
            if invite.guestEmails.isEmpty { delete(invite) }
        }
        try saveOrRollBack()
    }

    func deletePastInvites(before cutoff: Date) throws {
        let invites = try fetch(FetchDescriptor<PastInvite>(predicate: #Predicate { $0.confirmedAt < cutoff }))
        guard !invites.isEmpty else { return }
        for invite in invites { delete(invite) }
        try saveOrRollBack()
    }

    /// Without the rollback, a failed change would stay on screen and be saved with the next one.
    func saveOrRollBack() throws {
        do {
            try save()
        } catch {
            rollback()
            throw error
        }
    }
}
