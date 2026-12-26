@preconcurrency import AppAuth
import Foundation
import Synchronization

/// Stands in for Google's token endpoint. Shared by every test, so suites using it belong in `GoogleTests`.
final class TokenEndpoint: URLProtocol {
    /// Takes the request's form fields. Nil means offline.
    typealias Handler = @Sendable (String) -> (status: Int, body: Data)?

    private static let handler = Mutex<Handler>({ _ in nil })

    @MainActor static func install(_ newHandler: @escaping Handler) {
        handler.withLock { $0 = newHandler }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TokenEndpoint.self]
        OIDURLSessionProvider.setSession(URLSession(configuration: configuration))
    }

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let handler = Self.handler.withLock { $0 }
        guard let reply = handler(formFields()) else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let response = HTTPURLResponse(
            url: request.url!, statusCode: reply.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    /// URLSession hands a request's body to a URLProtocol as a stream.
    private func formFields() -> String {
        guard let stream = request.httpBodyStream else { return "" }
        stream.open()
        defer { stream.close() }
        var body = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 {
            body.append(contentsOf: buffer[..<count])
        }
        return String(bytes: body, encoding: .utf8) ?? ""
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
