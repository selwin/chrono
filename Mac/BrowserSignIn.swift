@preconcurrency import AppAuth
import AppKit

@MainActor
struct BrowserSignIn {
    var openURL: @MainActor (URL) -> Bool = { NSWorkspace.shared.open($0) }

    func signIn(_ client: GoogleClient, email: String? = nil) async throws -> OIDAuthState {
        let listener = OIDRedirectHTTPHandler(successURL: nil)
        var listenError: NSError?
        let redirectURL = listener.startHTTPListener(&listenError)
        if let listenError { throw listenError }

        let request = OIDAuthorizationRequest(
            configuration: OIDServiceConfiguration(
                authorizationEndpoint: URL(string: "https://accounts.google.com/o/oauth2/v2/auth")!,
                tokenEndpoint: URL(string: "https://oauth2.googleapis.com/token")!,
                issuer: URL(string: "https://accounts.google.com")!
            ),
            clientId: client.id,
            clientSecret: client.secret,
            scopes: [OIDScopeOpenID, OIDScopeEmail, GoogleClient.calendarScope],
            redirectURL: redirectURL,
            responseType: OIDResponseTypeCode,
            // `consent` makes Google send a refresh token every time.
            additionalParameters: email.map { ["prompt": "consent", "login_hint": $0] }
                ?? ["prompt": "select_account consent"]
        )
        let browser = DefaultBrowser(openURL: openURL)
        let result = FirstResult()

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                result.continuation = continuation
                listener.currentAuthorizationFlow = OIDAuthState.authState(
                    byPresenting: request, externalUserAgent: browser
                ) { authState, error in
                    if let authState {
                        result.finish(.success(authState))
                    } else {
                        result.finish(.failure(error ?? CancellationError()))
                    }
                }
            }
        } onCancel: {
            Task { @MainActor in
                // Stopping the listener isn't enough: once the browser has returned, AppAuth
                // is waiting for Google's tokens, and that can't be stopped.
                result.finish(.failure(CancellationError()))
                listener.cancelHTTPListener()
            }
        }
    }
}

/// AppAuth can still answer after Cancel, so only the first result counts.
@MainActor
private final class FirstResult {
    var continuation: CheckedContinuation<OIDAuthState, any Error>?

    func finish(_ result: sending Result<OIDAuthState, any Error>) {
        continuation?.resume(with: result)
        continuation = nil
    }
}

/// AppAuth's own Mac browser needs a window and expects a custom URL scheme, not a local port.
private final class DefaultBrowser: NSObject, OIDExternalUserAgent {
    private let openURL: @MainActor (URL) -> Bool

    init(openURL: @escaping @MainActor (URL) -> Bool) {
        self.openURL = openURL
    }

    func present(_ request: any OIDExternalUserAgentRequest, session: any OIDExternalUserAgentSession) -> Bool {
        let url = request.externalUserAgentRequestURL()!
        let openURL = openURL
        return MainActor.assumeIsolated { openURL(url) }
    }

    func dismiss(animated: Bool, completion: @escaping () -> Void) {
        completion()
    }
}
