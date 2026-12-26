@preconcurrency import AppAuth
import Foundation
import Synchronization
import Testing

/// Serialized because its suites share `TokenEndpoint` and `CalendarEndpoint`.
@Suite(.serialized) struct GoogleTests {}

extension GoogleTests {
    @MainActor
    struct BrowserSignInTests {
        @Test func returnsTheAccountTheBrowserSignedInTo() async throws {
            var authorizationParameters: [String: String] = [:]
            let signIn = BrowserSignIn { url in
                authorizationParameters = parameters(of: url)
                let nonce = authorizationParameters["nonce"]
                TokenEndpoint.install { _ in
                    (200, GoogleStub.tokenBody(id: "1", email: "budi@example.com", nonce: nonce))
                }
                sendRedirect(authorizationParameters, adding: "code=abc")
                return true
            }

            let authState = try await signIn.signIn(GoogleStub.client)

            #expect(authState.refreshToken == "refresh-1")
            #expect(authorizationParameters["prompt"] == "select_account consent")
            #expect(authorizationParameters["code_challenge_method"] == "S256")
            #expect(authorizationParameters["redirect_uri"]?.hasPrefix("http://127.0.0.1:") == true)
            #expect(authorizationParameters["scope"]?.contains(GoogleClient.calendarScope) == true)
        }

        @Test func reconnectingSuggestsTheAccountAndReportsADecline() async {
            var authorizationParameters: [String: String] = [:]
            let signIn = BrowserSignIn { url in
                authorizationParameters = parameters(of: url)
                sendRedirect(authorizationParameters, adding: "error=access_denied")
                return true
            }
            let error = await #expect(throws: NSError.self) {
                try await signIn.signIn(GoogleStub.client, email: "budi@example.com")
            }

            #expect(authorizationParameters["login_hint"] == "budi@example.com")
            #expect(authorizationParameters["prompt"] == "consent")
            #expect(error?.domain == OIDOAuthAuthorizationErrorDomain)
            #expect(error?.code == OIDErrorCodeOAuth.accessDenied.rawValue)
        }

        @Test func cancellingStopsWaitingForTheBrowser() async {
            var task: Task<OIDAuthState, any Error>?
            let signIn = BrowserSignIn { _ in
                task?.cancel()
                return true
            }
            task = Task { try await signIn.signIn(GoogleStub.client) }
            await #expect(throws: CancellationError.self) { _ = try await task?.value }
        }

        @Test func cancellingStopsWaitingForTokensAndIgnoresALateReply() async throws {
            let reply = HeldReply()
            let signIn = BrowserSignIn { url in
                let nonce = parameters(of: url)["nonce"]
                TokenEndpoint.install { _ in
                    reply.hold()
                    return (200, GoogleStub.tokenBody(id: "1", email: "budi@example.com", nonce: nonce))
                }
                sendRedirect(parameters(of: url), adding: "code=abc")
                return true
            }
            let task = Task { try await signIn.signIn(GoogleStub.client) }
            try await reply.waitForRequest()

            task.cancel()
            await #expect(throws: CancellationError.self) { _ = try await task.value }

            // Finishing twice would crash, so give the late reply time to arrive.
            reply.release()
            try await Task.sleep(for: .milliseconds(200))
        }

        private func parameters(of url: URL) -> [String: String] {
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
        }

        private func sendRedirect(_ authorizationParameters: [String: String], adding result: String) {
            let redirect = authorizationParameters["redirect_uri"]!
            let url = URL(string: "\(redirect)?state=\(authorizationParameters["state"]!)&\(result)")!
            URLSession.shared.dataTask(with: url).resume()
        }
    }
}
