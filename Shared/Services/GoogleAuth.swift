@preconcurrency import AppAuth
import Foundation
import Observation

/// Sign-in runs here, not in a view, so it survives its window closing while the browser is in front.
@MainActor @Observable
final class GoogleAuth {
    /// Each platform supplies its own.
    typealias SignIn = @MainActor (_ client: GoogleClient, _ email: String?) async throws -> OIDAuthState

    struct ErrorMessage: Equatable {
        let text: String
        /// The reason Google or macOS gave, if `text` doesn't say it.
        var detail: String?
    }

    let client: GoogleClient?
    private(set) var errorMessage: ErrorMessage?
    var isSigningIn: Bool { signInTask != nil }

    /// In seconds. Access tokens with less time left are replaced before they are used.
    private static let minimumRemainingLifetime: TimeInterval = 10 * 60

    private var signInTask: Task<Void, Never>?
    /// By account key. Shared, because the second of two refreshes would find the tokens changed and fail.
    private var refreshTasks: [String: Task<String, any Error>] = [:]
    private let accountService: AccountService
    private let signIn: SignIn

    init(client: GoogleClient?, accountService: AccountService, signIn: @escaping SignIn) {
        self.client = client
        self.accountService = accountService
        self.signIn = signIn
    }

    func connect(reconnecting account: Account? = nil) async {
        guard signInTask == nil, let client else { return }
        errorMessage = nil
        let expected = account.map { (key: $0.key, email: $0.email) }
        let task = Task {
            do {
                let authState = try await signIn(client, expected?.email)
                try Task.checkCancellation()
                try save(authState, expected: expected)
            } catch is CancellationError {
                // The user pressed Cancel.
            } catch {
                errorMessage = Self.describe(error)
            }
        }
        signInTask = task
        await task.value
        signInTask = nil
    }

    func cancelConnect() {
        signInTask?.cancel()
    }

    /// Google still lists chrono as allowed afterwards.
    func remove(_ account: Account) {
        errorMessage = nil
        let email = account.email
        do {
            try accountService.remove(account)
        } catch {
            errorMessage = ErrorMessage(text: "Couldn’t remove \(email).", detail: error.localizedDescription)
        }
    }

    func checkAccounts() async {
        do {
            let checks = try accountService.accounts(of: .google).map { account in
                Task { _ = try? await refreshAccessToken(for: account) }
            }
            for check in checks { await check.value }
        } catch {
            errorMessage = ErrorMessage(
                text: "Couldn’t read your saved accounts.", detail: error.localizedDescription)
        }
    }

    /// The saved access token while it has time left, or else a new one. `rejectedToken` is one Google
    /// has refused, so it is never returned, however long it has left.
    func getAccessToken(for account: Account, rejectedToken: String? = nil) async throws -> String {
        // The saved token may be the one being replaced.
        if let task = refreshTasks[account.key] { return try await task.value }
        // Only a refresh can clear an account's problem. A failed read is also left to it, because it records why.
        if account.state == .connected, let saved = try? savedAuthState(of: account)?.authState.lastTokenResponse,
            let accessToken = saved.accessToken, accessToken != rejectedToken,
            let expiresAt = saved.accessTokenExpirationDate,
            expiresAt.timeIntervalSinceNow > Self.minimumRemainingLifetime
        {
            return accessToken
        }
        return try await refreshAccessToken(for: account)
    }

    func refreshAccessToken(for account: Account) async throws -> String {
        let key = account.key
        if let task = refreshTasks[key] { return try await task.value }
        let task = Task {
            defer { refreshTasks[key] = nil }
            return try await refreshAndSaveState(of: account)
        }
        refreshTasks[key] = task
        return try await task.value
    }

    private func refreshAndSaveState(of account: Account) async throws -> String {
        do {
            let accessToken = try await requestAccessToken(for: account)
            try accountService.setState(.connected, for: account)
            return accessToken
        } catch {
            saveProblem(error, on: account)
            throw error
        }
    }

    /// Always asks Google, because a saved access token can still have time left after
    /// the user revokes chrono.
    private func requestAccessToken(for account: Account) async throws -> String {
        guard let (saved, authState) = try savedAuthState(of: account), authState.refreshToken != nil
        else { throw GoogleAuthError.missingTokens }

        authState.setNeedsTokenRefresh()
        let result: Result<String, any Error> = await withCheckedContinuation { continuation in
            authState.performAction { accessToken, _, error in
                if let accessToken, error == nil {
                    continuation.resume(returning: .success(accessToken))
                } else {
                    continuation.resume(returning: .failure(error ?? URLError(.badServerResponse)))
                }
            }
        }

        // If the account was removed or reconnected meanwhile, this answer is out of date.
        guard try accountService.tokens(for: account) == saved else { throw CancellationError() }
        let accessToken = try result.get()
        try accountService.saveTokens(Self.archive(authState), for: account)
        return accessToken
    }

    /// Nil if it is missing or unreadable.
    private func savedAuthState(of account: Account) throws -> (data: Data, authState: OIDAuthState)? {
        guard let data = try accountService.tokens(for: account),
            let authState = try? NSKeyedUnarchiver.unarchivedObject(ofClass: OIDAuthState.self, from: data)
        else { return nil }
        return (data, authState)
    }

    private func saveProblem(_ error: any Error, on account: Account) {
        guard let problem = Self.problem(from: error) else { return }
        // Failing to check a refused account doesn't mean Google accepts it again.
        if problem.state == .checkFailed, account.state == .needsReconnect { return }
        do {
            try accountService.setState(
                problem.state, errorCode: problem.code, errorDescription: problem.description, for: account)
        } catch {
            errorMessage = ErrorMessage(
                text: "Couldn’t save the status of \(account.email).", detail: error.localizedDescription)
        }
    }

    private static func problem(from error: any Error) -> (state: Account.State, code: String, description: String)? {
        switch error {
        case is CancellationError:
            return nil
        case GoogleAuthError.missingTokens:
            return (.needsReconnect, "missing_tokens", error.localizedDescription)
        case let error as KeychainError:
            return (.checkFailed, "keychain \(error.status)", error.localizedDescription)
        default:
            break
        }

        let error = error as NSError
        if error.domain == OIDOAuthTokenErrorDomain {
            let reply = error.userInfo[OIDOAuthErrorResponseErrorKey] as? [String: Any]
            let code = reply?["error"] as? String ?? "\(error.code)"
            return (.needsReconnect, code, reply?["error_description"] as? String ?? code)
        }
        // Being offline says nothing about the account.
        if error.domain == OIDGeneralErrorDomain, error.code == OIDErrorCode.networkError.rawValue { return nil }
        // AppAuth wraps the HTTP status in another error.
        let cause = error.underlyingErrors.first as NSError? ?? error
        return (.checkFailed, "\(cause.domain) \(cause.code)", error.localizedDescription)
    }

    private func save(_ authState: OIDAuthState, expected: (key: String, email: String)?) throws {
        // Google lets people untick the calendar permission and still finish signing in.
        guard authState.scope?.split(separator: " ").contains(Substring(GoogleClient.calendarScope)) == true else {
            throw GoogleAuthError.missingCalendarAccess
        }
        guard let token = authState.lastTokenResponse?.idToken.flatMap(OIDIDToken.init(idTokenString:)),
            let email = token.claims["email"] as? String
        else { throw GoogleAuthError.missingIdentity }
        if let expected, expected.key != Account.key(.google, token.subject) {
            throw GoogleAuthError.wrongAccount(email, expected: expected.email)
        }

        try accountService.save(
            provider: .google, externalID: token.subject, email: email, tokens: Self.archive(authState))
    }

    private static func archive(_ authState: OIDAuthState) throws -> Data {
        try NSKeyedArchiver.archivedData(withRootObject: authState, requiringSecureCoding: true)
    }

    private static func describe(_ error: any Error) -> ErrorMessage {
        // These already say what to do.
        if let error = error as? GoogleAuthError { return ErrorMessage(text: error.localizedDescription) }
        let nsError = error as NSError
        if nsError.domain == OIDOAuthAuthorizationErrorDomain,
            nsError.code == OIDErrorCodeOAuth.accessDenied.rawValue
        {
            return ErrorMessage(text: "Google didn’t connect the account because access was declined.")
        }
        return ErrorMessage(
            text: "Google didn’t finish signing you in. Try connecting the account again.",
            detail: error.localizedDescription)
    }
}

enum GoogleAuthError: LocalizedError {
    case missingCalendarAccess
    case missingIdentity
    case wrongAccount(String, expected: String)
    case missingTokens

    var errorDescription: String? {
        switch self {
        case .missingCalendarAccess:
            "chrono needs permission to manage your calendar events. Connect again and tick the Calendar box."
        case .missingIdentity:
            "Google didn't say which account this is. Try connecting again."
        case .wrongAccount(let email, let expected):
            "You signed in as \(email), so nothing changed. Reconnect again and choose \(expected)."
        case .missingTokens:
            "The saved sign-in is missing or unreadable."
        }
    }
}
