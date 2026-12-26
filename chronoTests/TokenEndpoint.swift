@preconcurrency import AppAuth
import Foundation
import Synchronization

/// Stands in for Google's token endpoint. Shared by every test, so suites using it belong in `GoogleTests`.
final class TokenEndpoint: StubEndpoint {
    /// Takes the request's form fields. Nil means offline.
    typealias Handler = @Sendable (String) -> (status: Int, body: Data)?

    private static let handler = Mutex<Handler>({ _ in nil })

    @MainActor static func install(_ newHandler: @escaping Handler) {
        handler.withLock { $0 = newHandler }
        OIDURLSessionProvider.setSession(session())
    }

    override static func reply(to request: URLRequest, body: Data) throws -> (status: Int, body: Data) {
        let handler = handler.withLock { $0 }
        guard let reply = handler(String(bytes: body, encoding: .utf8) ?? "") else {
            throw URLError(.notConnectedToInternet)
        }
        return reply
    }
}

/// Lets a test act while Google is "answering". Both waits give up after 5 seconds, so a
/// broken test fails instead of hanging.
final class HeldReply: Sendable {
    private let arrived = AsyncStream<Void>.makeStream()
    private let released = DispatchSemaphore(value: 0)

    func hold() {
        arrived.continuation.yield()
        _ = released.wait(timeout: .now() + 5)
    }

    func waitForRequest() async throws {
        let timeout = Task {
            try await Task.sleep(for: .seconds(5))
            arrived.continuation.finish()
        }
        defer { timeout.cancel() }
        for await _ in arrived.stream { return }
        throw URLError(.timedOut)
    }

    func release() { released.signal() }
}
