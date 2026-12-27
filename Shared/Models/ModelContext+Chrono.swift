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

    /// Deletes contacts with this email from all accounts.
    func deleteContacts(withEmail email: String) throws {
        let normalizedEmail = email.lowercased()
        let contacts = try fetch(FetchDescriptor<Contact>(predicate: #Predicate { $0.email == normalizedEmail }))
        for contact in contacts { delete(contact) }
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
