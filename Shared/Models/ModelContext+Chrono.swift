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
