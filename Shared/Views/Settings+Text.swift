extension Account {
    var statusText: String {
        switch state {
        case .connected: "Connected"
        case .needsReconnect: "Needs reconnecting"
        case .checkFailed: "Couldn’t check this account"
        }
    }

    /// Why the account has a problem, if Google or macOS said.
    var problemDetail: String? { state == .connected ? nil : errorDescription }
}

extension AddressBook.Access {
    var note: String {
        switch self {
        case .notAsked, .allowed: "Also suggest people you haven’t invited yet."
        case .refused: "Contacts access is off. You can turn it on in System Settings."
        }
    }

    /// Nil when there is nothing left to do.
    var buttonTitle: String? {
        switch self {
        case .notAsked: "Allow access"
        case .allowed: nil
        case .refused: "System Settings"
        }
    }
}
