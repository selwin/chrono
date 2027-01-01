/// What the Accounts part of Settings shows.
enum AccountsStatus: Equatable {
    /// This build has no Google client ID.
    case notSetUp
    case signingIn(clientID: String)
    case noAccounts
    /// Some of the accounts may need attention.
    case hasAccounts

    init(clientID: String?, isSigningIn: Bool, hasAccounts: Bool) {
        guard let clientID else {
            self = .notSetUp
            return
        }
        if isSigningIn {
            self = .signingIn(clientID: clientID)
        } else {
            self = hasAccounts ? .hasAccounts : .noAccounts
        }
    }

    /// Whether Video calls and Guest suggestions are shown too.
    var showsOtherParts: Bool { self == .hasAccounts }
}
