import Foundation
@testable import ReefrWallet

/// Answers CoinGecko price requests with `$1` per asset. Each stub has its own host, so its own quota.
final class CoinGeckoStubURLProtocol: URLProtocol, @unchecked Sendable {
    struct Stub {
        let baseURL: URL
        let session: URLSession

        var requests: [URLRequest] {
            CoinGeckoStubURLProtocol.lock.withLock {
                CoinGeckoStubURLProtocol.captured[baseURL.host() ?? ""] ?? []
            }
        }

        /// The distinct paths asked for, without the API's prefix.
        var paths: [String] {
            Set(requests.compactMap { $0.url?.path().replacing("/api/v3/", with: "") }).sorted()
        }

        func source() -> CoinGeckoPriceSource {
            CoinGeckoPriceSource(apiKey: "demo-key", baseURL: baseURL, session: session)
        }
    }

    private struct Script {
        let isListed: @Sendable (String) -> Bool
        let response: String?
        let status: Int
    }

    private static let lock = NSLock()
    private nonisolated(unsafe) static var captured: [String: [URLRequest]] = [:]
    private nonisolated(unsafe) static var scripts: [String: Script] = [:]

    /// - Parameters:
    ///   - response: Replaces the prices.
    ///   - isListed: Whether an asset, given lowercased, has a price.
    static func make(
        status: Int = 200,
        response: String? = nil,
        isListed: @escaping @Sendable (String) -> Bool = { _ in true }
    ) -> Stub {
        let host = "coingecko-\(UUID().uuidString.lowercased()).test"
        lock.withLock { scripts[host] = Script(isListed: isListed, response: response, status: status) }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CoinGeckoStubURLProtocol.self]
        return Stub(
            baseURL: URL(string: "https://\(host)/api/v3")!,
            session: URLSession(configuration: configuration)
        )
    }

    override static func canInit(with request: URLRequest) -> Bool { true }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let url = request.url!
        let host = url.host() ?? ""

        let script = Self.lock.withLock {
            Self.captured[host, default: []].append(request)
            return Self.scripts[host]
        }

        let assets = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
            .first { ["contract_addresses", "ids"].contains($0.name) }?.value?
            .split(separator: ",").map(String.init) ?? []

        let prices = assets
            .filter { script?.isListed($0.lowercased()) == true }
            .map { #""\#($0)":{"usd":1}"# }
            .joined(separator: ",")

        let response = HTTPURLResponse(
            url: url,
            statusCode: script?.status ?? 404,
            httpVersion: nil,
            headerFields: nil
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data((script?.response ?? "{\(prices)}").utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
