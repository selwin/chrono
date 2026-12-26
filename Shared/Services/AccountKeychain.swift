import Foundation
import Security

struct AccountKeychain: Sendable {
    let service: String

    func save(_ tokens: Data, for key: String) throws {
        let value: [CFString: Any] = [kSecValueData: tokens]
        var status = SecItemUpdate(query(key) as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query(key).merging(value) { $1 } as CFDictionary, nil)
        }
        try check(status)
    }

    func tokens(for key: String) throws -> Data? {
        var result: CFTypeRef?
        let query = self.query(key).merging([kSecReturnData: true]) { $1 }
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        try check(status)
        return result as? Data
    }

    func delete(_ key: String) throws {
        let status = SecItemDelete(query(key) as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }

    private func query(_ key: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: key]
    }

    private func check(_ status: OSStatus) throws {
        if status != errSecSuccess { throw KeychainError(status: status, service: service) }
    }
}

struct KeychainError: LocalizedError {
    let status: OSStatus
    let service: String

    var errorDescription: String? {
        // macOS lets only the app that saved an entry delete it, and an unsigned
        // rebuild counts as a different app.
        if status == errSecInvalidOwnerEdit {
            return "A different build of chrono saved this account, so macOS won't let this one remove it. "
                + "Delete “\(service)” in Keychain Access, then try again."
        }
        return SecCopyErrorMessageString(status, nil) as String? ?? "Keychain error \(status)."
    }
}
