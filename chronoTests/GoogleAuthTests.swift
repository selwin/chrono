@preconcurrency import AppAuth
import Foundation
import SwiftData
import Synchronization
import Testing

extension GoogleTests {
    @MainActor
    final class GoogleAuthTests {
        private let keychain = AccountKeychain(service: "com.selwin.chronoTests.\(UUID())")
        private let folder = URL.temporaryDirectory.appending(path: "chronoTests-\(UUID())")

        isolated deinit {
            for key in ["google:1", "google:2"] { try? keychain.delete(key) }
            try? FileManager.default.removeItem(at: folder)
        }

        /// Keep the result: accounts stop working once their container is gone.
        private func openAccountService() throws -> AccountService {
            let container = try AccountService.openContainer(at: folder.appending(path: "test.store"))
            return AccountService(container: container, keychain: keychain)
        }

        @discardableResult
        private func connect(
            _ id: String, _ email: String, to accountService: AccountService, reconnecting account: Account? = nil,
            scope: String = GoogleStub.allScopes, refreshToken: String? = nil, expiresIn: Int = 3600
        ) async -> GoogleAuth {
            let auth = GoogleAuth(client: GoogleStub.client, accountService: accountService) { _, _ in
                GoogleStub.authState(
                    id: id, email: email, scope: scope, refreshToken: refreshToken, expiresIn: expiresIn)
            }
            await auth.connect(reconnecting: account)
            return auth
        }

        private func refreshToken(of key: String) throws -> String? {
            guard let saved = try keychain.tokens(for: key) else { return nil }
            return try NSKeyedUnarchiver.unarchivedObject(ofClass: OIDAuthState.self, from: saved)?.refreshToken
        }

        @Test func accountsAndTheirStateSurviveARestart() async throws {
            let firstLaunch = try openAccountService()
            await connect("1", "budi@example.com", to: firstLaunch)
            await connect("2", "ana@example.com", to: firstLaunch)
            try firstLaunch.setState(.needsReconnect, for: #require(try firstLaunch.account("google:2")))

            let secondLaunch = try openAccountService()
            let states = try secondLaunch.accounts(of: .google).map { ($0.key, $0.state) }
            #expect(
                Dictionary(uniqueKeysWithValues: states) == ["google:1": .connected, "google:2": .needsReconnect])
        }

        @Test func signingInAgainUpdatesTheSameAccount() async throws {
            let firstLaunch = try openAccountService()
            await connect("1", "budi@example.com", to: firstLaunch)
            let firstConnected = try #require(try firstLaunch.account("google:1")?.connectedAt)
            await connect("1", "budi.new@example.com", to: firstLaunch, refreshToken: "newer")

            let secondLaunch = try openAccountService()
            let budi = try #require(try secondLaunch.account("google:1"))
            #expect(budi.email == "budi.new@example.com")
            #expect(budi.connectedAt > firstConnected)
            #expect(try refreshToken(of: "google:1") == "newer")
            #expect(try secondLaunch.accounts(of: .google).count == 1)
        }

        @Test func removedAccountStaysRemovedAfterARestart() async throws {
            let firstLaunch = try openAccountService()
            await connect("1", "budi@example.com", to: firstLaunch)
            await connect("2", "ana@example.com", to: firstLaunch)
            try firstLaunch.remove(#require(try firstLaunch.account("google:2")))

            let secondLaunch = try openAccountService()
            #expect(try secondLaunch.accounts(of: .google).map(\.key) == ["google:1"])
            #expect(try keychain.tokens(for: "google:2") == nil)
        }

        @Test func accountWithoutCalendarPermissionIsNotSaved() async throws {
            let accountService = try openAccountService()
            let auth = await connect("1", "budi@example.com", to: accountService, scope: "openid email")
            #expect(try accountService.accounts(of: .google).isEmpty)
            #expect(auth.errorMessage?.text.contains("tick the Calendar box") == true)
        }

        @Test func anUnexpectedSignInErrorKeepsItsReasonAsDetail() async throws {
            let auth = GoogleAuth(client: GoogleStub.client, accountService: try openAccountService()) { _, _ in
                throw URLError(.timedOut)
            }
            await auth.connect()
            #expect(auth.errorMessage?.text.contains("Try connecting the account again") == true)
            #expect(auth.errorMessage?.detail == URLError(.timedOut).localizedDescription)
        }

        @Test func cancellingReportsNothingAndAllowsAnotherTry() async throws {
            let accountService = try openAccountService()
            let (started, start) = AsyncStream<Void>.makeStream()
            var attempts = 0
            let auth = GoogleAuth(client: GoogleStub.client, accountService: accountService) { _, _ in
                attempts += 1
                if attempts == 1 {
                    start.yield()
                    try await Task.sleep(for: .seconds(60))
                }
                return GoogleStub.authState(id: "1", email: "budi@example.com")
            }
            let firstTry = Task { await auth.connect() }
            for await _ in started { break }
            #expect(auth.isSigningIn)
            auth.cancelConnect()
            await firstTry.value
            #expect(!auth.isSigningIn)
            #expect(auth.errorMessage == nil)
            #expect(try accountService.accounts(of: .google).isEmpty)

            await auth.connect()
            #expect(try accountService.account("google:1") != nil)
        }

        /// Both saved access tokens still have an hour left, so only asking Google can tell them apart.
        @Test func onlyTheRevokedAccountNeedsReconnecting() async throws {
            let accountService = try openAccountService()
            await connect("1", "budi@example.com", to: accountService)
            let auth = await connect("2", "ana@example.com", to: accountService)
            let ana = try #require(try accountService.account("google:2"))
            TokenEndpoint.install { fields in
                fields.contains("refresh_token=refresh-1")
                    ? (400, Data(#"{"error": "invalid_grant"}"#.utf8))
                    : (200, GoogleStub.tokenBody(id: "2", email: "ana@example.com", accessToken: "new"))
            }

            await auth.checkAccounts()
            #expect(try accountService.account("google:1")?.state == .needsReconnect)
            #expect(ana.state == .connected)
            #expect(try await auth.refreshAccessToken(for: ana) == "new")
        }

        @Test func eachCheckUpdatesTheAccountsState() async throws {
            let accountService = try openAccountService()
            let auth = await connect("1", "budi@example.com", to: accountService)
            let budi = try #require(try accountService.account("google:1"))
            func check(_ reply: @escaping TokenEndpoint.Handler) async {
                TokenEndpoint.install(reply)
                await auth.checkAccounts()
            }

            // Offline.
            await check { _ in nil }
            #expect(budi.state == .connected)

            await check { _ in (503, Data()) }
            #expect(budi.state == .checkFailed)
            #expect(budi.errorCode?.hasSuffix("503") == true)
            #expect(budi.errorDescription != nil)

            await check { _ in (200, GoogleStub.tokenBody(id: "1", email: "budi@example.com")) }
            #expect(budi.state == .connected)
            #expect(budi.errorCode == nil)
            #expect(budi.errorDescription == nil)

            await check { _ in
                (400, Data(#"{"error": "invalid_grant", "error_description": "Token revoked."}"#.utf8))
            }
            #expect(budi.state == .needsReconnect)
            #expect(budi.errorCode == "invalid_grant")
            #expect(budi.errorDescription == "Token revoked.")

            await check { _ in (503, Data()) }
            #expect(budi.state == .needsReconnect)

            try keychain.delete("google:1")
            await auth.checkAccounts()
            #expect(budi.errorCode == "missing_tokens")
        }

        @Test func reconnectingAcceptsOnlyTheSameAccount() async throws {
            let accountService = try openAccountService()
            await connect("1", "budi@example.com", to: accountService)
            let budi = try #require(try accountService.account("google:1"))
            try accountService.setState(.needsReconnect, errorCode: "invalid_grant", for: budi)

            let auth = await connect("2", "ana@example.com", to: accountService, reconnecting: budi)
            #expect(budi.state == .needsReconnect)
            #expect(try accountService.account("google:2") == nil)
            #expect(try keychain.tokens(for: "google:2") == nil)
            #expect(auth.errorMessage?.text.contains("choose budi@example.com") == true)

            await connect("1", "budi@example.com", to: accountService, reconnecting: budi)
            #expect(budi.state == .connected)
            #expect(budi.errorCode == nil)

            // Also clears the earlier sign-in error.
            auth.remove(budi)
            #expect(auth.errorMessage == nil)
        }

        @Test func simultaneousRefreshesShareOneRequest() async throws {
            let accountService = try openAccountService()
            let auth = await connect("1", "budi@example.com", to: accountService)
            let budi = try #require(try accountService.account("google:1"))
            let requests = Mutex(0)
            TokenEndpoint.install { _ in
                let count = requests.withLock { count in
                    count += 1
                    return count
                }
                return (200, GoogleStub.tokenBody(id: "1", email: "budi@example.com", accessToken: "new\(count)"))
            }

            let first = Task { try await auth.refreshAccessToken(for: budi) }
            let second = Task { try await auth.refreshAccessToken(for: budi) }
            #expect(try await first.value == "new1")
            #expect(try await second.value == "new1")

            // Only a refresh in progress is shared.
            #expect(try await auth.refreshAccessToken(for: budi) == "new2")
        }

        @Test func getAccessTokenReusesTheSavedTokenUntilTenMinutesBeforeItExpires() async throws {
            let accountService = try openAccountService()
            TokenEndpoint.install { _ in
                (200, GoogleStub.tokenBody(id: "1", email: "budi@example.com", accessToken: "new"))
            }

            let auth = await connect("1", "budi@example.com", to: accountService, expiresIn: 11 * 60)
            let budi = try #require(try accountService.account("google:1"))
            #expect(try await auth.getAccessToken(for: budi) == "access-1")

            await connect("1", "budi@example.com", to: accountService, expiresIn: 9 * 60)
            #expect(try await auth.getAccessToken(for: budi) == "new")
            // The new one is saved and reused too.
            TokenEndpoint.install { _ in nil }
            #expect(try await auth.getAccessToken(for: budi) == "new")
        }

        @Test func getAccessTokenReplacesATokenThatMayNotWork() async throws {
            let accountService = try openAccountService()
            let auth = await connect("1", "budi@example.com", to: accountService)
            let budi = try #require(try accountService.account("google:1"))
            let reply = HeldReply()
            TokenEndpoint.install { _ in
                reply.hold()
                return (200, GoogleStub.tokenBody(id: "1", email: "budi@example.com", accessToken: "new"))
            }
            let replacement = Task { try await auth.getAccessToken(for: budi, rejectedToken: "access-1") }
            try await reply.waitForRequest()
            // Immediate, so it asks before the replacement arrives.
            let meanwhile = Task.immediate { try await auth.getAccessToken(for: budi) }
            reply.release()
            #expect(try await replacement.value == "new")
            #expect(try await meanwhile.value == "new")

            // Another request already replaced the rejected one.
            TokenEndpoint.install { _ in
                (200, GoogleStub.tokenBody(id: "1", email: "budi@example.com", accessToken: "newer"))
            }
            #expect(try await auth.getAccessToken(for: budi, rejectedToken: "access-1") == "new")

            try accountService.setState(.checkFailed, for: budi)
            #expect(try await auth.getAccessToken(for: budi) == "newer")
            #expect(budi.state == .connected)
        }

        @Test func removingAnAccountDuringItsCheckDoesNotBringItBack() async throws {
            let accountService = try openAccountService()
            let auth = await connect("1", "budi@example.com", to: accountService)
            let reply = HeldReply()
            TokenEndpoint.install { _ in
                reply.hold()
                return (200, GoogleStub.tokenBody(id: "1", email: "budi@example.com"))
            }
            let check = Task { await auth.checkAccounts() }
            try await reply.waitForRequest()
            try accountService.remove(#require(try accountService.account("google:1")))
            reply.release()
            await check.value

            #expect(try accountService.accounts(of: .google).isEmpty)
            #expect(try keychain.tokens(for: "google:1") == nil)
        }
    }
}
