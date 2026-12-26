import Foundation

/// Gets an account's access token. Pass the one Google just refused as `rejectedToken`, so it isn't returned again.
typealias GetAccessToken = @MainActor (_ account: Account, _ rejectedToken: String?) async throws -> String

/// Runs `request` with the account's access token, and once more with a new one if Google answers 401.
/// A saved token can stop working early, such as when the user revokes chrono.
@MainActor
func withAccessToken<Reply>(
    for account: Account, from getAccessToken: GetAccessToken, _ request: @MainActor (String) async throws -> Reply
) async throws -> Reply {
    let token = try await getAccessToken(account, nil)
    do {
        return try await request(token)
    } catch let response as CalendarAPI.ErrorResponse where response.status == 401 {
        // The account was removed while Google answered, and reading it would crash.
        guard account.modelContext != nil else { throw CancellationError() }
        return try await request(try await getAccessToken(account, token))
    }
}
