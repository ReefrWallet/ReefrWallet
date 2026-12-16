//
//  ProviderEndpoints.swift
//  Reefr Wallet
//
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import Foundation
import RequestPool

/// The quotas of the web APIs the app calls itself; WalletKit has those of blockchain nodes. See ADR-085.
///
/// A scope keeps the first policy it is used with, so everything that names the same scope must set the same one.
enum ProviderEndpoints {
    /// Instances known to allow this rate. Others go unlimited until they refuse.
    private static let blockscoutRates: [String: Double] = [
        "https://arbitrum-sepolia.blockscout.com": 2,
        "https://arbitrum.blockscout.com": 2,
        "https://eth-sepolia.blockscout.com": 2,
        "https://eth.blockscout.com": 2
    ]

    /// CoinGecko's free plan counts successful calls per calendar month.
    static let coinGeckoMonthlyCalls = 10_000

    /// A host nothing is known about, such as one that serves NFT metadata.
    static func anyHost(_ url: URL) -> RequestEndpoint {
        let origin = RequestEndpoint.origin(of: url)
        return RequestEndpoint(id: EndpointId(origin), rateScope: RateScope(ScopeId(origin), .adaptive()))
    }

    /// A Blockscout instance. Its Etherscan-compatible API may refuse with status 200.
    static func blockscout(_ url: URL) -> RequestEndpoint {
        let origin = RequestEndpoint.origin(of: url)
        let rate = blockscoutRates[origin].map { RatePolicy.known(perSecond: $0, burst: 1) } ?? .adaptive()

        return RequestEndpoint(id: EndpointId(origin), rateScope: RateScope(ScopeId(origin), rate)) { reply in
            refusal(in: reply).flatMap { isThrottling($0) ? .rate(ScopeId(origin)) : nil }
        }
    }

    /// CoinGecko, by API key or, without one, by address.
    static func coinGecko(_ url: URL, apiKey: String?) -> RequestEndpoint {
        let origin = RequestEndpoint.origin(of: url)

        return RequestEndpoint(
            id: EndpointId(origin),
            rateScope: RateScope(
                ScopeId(origin, secret: apiKey ?? ""),
                .known(perSecond: 0.5, burst: 1)
            ),
            periodScopes: apiKey.map { [coinGeckoAllowance(url, apiKey: $0)] } ?? []
        )
    }

    static func coinGeckoAllowance(_ url: URL, apiKey: String) -> PeriodScope {
        PeriodScope(
            ScopeId(RequestEndpoint.origin(of: url) + " month", secret: apiKey),
            PeriodPolicy(allowance: .init(credits: coinGeckoMonthlyCalls, per: .month))
        )
    }

    /// Etherscan, which refuses with status 200 and the reason in the body.
    ///
    /// Its free plan allows 3 requests per second and a daily number per key, plus a pool per chain that all free
    /// keys share.
    static func etherscan(_ url: URL, apiKey: String, chainId: UInt64) -> RequestEndpoint {
        let origin = RequestEndpoint.origin(of: url)
        let rate = ScopeId(origin, secret: apiKey)
        let chainPool = ScopeId("\(origin) free pool \(chainId)")
        let daily = ScopeId(origin + " day", secret: apiKey)

        return RequestEndpoint(
            id: EndpointId(origin),
            rateScope: RateScope(rate, .known(perSecond: 2.5, burst: 1)),
            periodScopes: [PeriodScope(daily), PeriodScope(chainPool)]
        ) { reply in
            guard let text = refusal(in: reply) else {
                return nil
            }

            if text.localizedCaseInsensitiveContains("free api limit") {
                return .period(chainPool, end: resetTime(in: text).map(QuotaSignal.End.at) ?? .unknown)
            }

            guard isThrottling(text) else {
                return nil
            }

            return text.localizedCaseInsensitiveContains("daily") ? .period(daily) : .rate(rate)
        }
    }

    /// Hyperliquid's `/info`, charged by the documented weight of each query: 1,200 per minute and address, half of
    /// which is left to the in-app browser.
    static func hyperliquidInfo(_ url: URL) -> RequestEndpoint {
        let origin = RequestEndpoint.origin(of: url)

        return RequestEndpoint(
            id: EndpointId(origin),
            rateScope: RateScope(
                ScopeId(origin + " weight"),
                .known(perSecond: 10, burst: 100, largestCost: 60)
            )
        )
    }

    // MARK: - Private

    private static func isThrottling(_ text: String) -> Bool {
        ["rate limit", "too many requests"].contains { text.localizedCaseInsensitiveContains($0) }
    }

    /// The reason an Etherscan-style API gives in a successful reply for not answering.
    private static func refusal(in reply: QuotaReply) -> String? {
        struct Body: Decodable {
            let message: String?
            let result: String?
        }

        // Results can be large; refusals aren't.
        guard case let .http(reply) = reply, reply.status == 200, reply.data.count < 1_024,
              let body = try? JSONDecoder().decode(Body.self, from: reply.data)
        else {
            return nil
        }

        return [body.message, body.result].compactMap(\.self).joined(separator: " ")
    }

    /// From a text like "Resets 2026-06-24 12:00:00 UTC".
    private static func resetTime(in text: String) -> Date? {
        guard let match = text.firstMatch(of: /(\d{4}-\d{2}-\d{2})[ T](\d{2}:\d{2}:\d{2})/) else {
            return nil
        }

        return try? Date("\(match.1)T\(match.2)Z", strategy: .iso8601)
    }
}
