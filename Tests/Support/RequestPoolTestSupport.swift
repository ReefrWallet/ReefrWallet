import Foundation
import RequestPool

extension HTTPReply {
    /// A reply with `status`, as an HTTP service throws it in `TransportError.status`.
    static func stub(_ status: Int, body: String = "") -> HTTPReply {
        let url = URL(string: "https://api.example")!
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        return HTTPReply(data: Data(body.utf8), response: response)
    }
}

extension TransportError {
    /// What a request throws once a server has refused it with HTTP 429.
    static func throttled(end: QuotaSignal.End = .unknown) -> TransportError {
        .quota(.rate("api.example", end: end), .stub(429))
    }
}

/// Runs `operation` with quotas of its own, kept in memory.
nonisolated(nonsending) func withOwnRequestPool<Value>(
    _ operation: nonisolated(nonsending) () async throws -> Value
) async rethrows -> Value {
    try await RequestPool(storage: .none).channel("test").run("test", priority: .standard, operation: operation)
}
