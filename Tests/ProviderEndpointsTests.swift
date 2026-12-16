// The quotas of the web APIs the app calls itself, against a server that enforces them (ADR-085).

import Foundation
import RequestPool
import RequestPoolTestServer
import Testing
@testable import ReefrWallet

@Suite(.timeLimit(.minutes(1)))
struct ProviderEndpointsTests {
    // MARK: - CoinGecko

    @Test func onlySuccessfulCoinGeckoCallsCountTowardsTheMonth() async throws {
        let server = TestServer { request in
            request.path.hasSuffix("/missing") ? TestReply(status: 404) : TestReply(body: "{}")
        }

        let url = try await server.start()
        let pool = RequestPool(storage: .none)
        let endpoint = ProviderEndpoints.coinGecko(url, apiKey: "key")

        for path in ["ping", "missing"] {
            let request = URLRequest(url: url.appending(path: path))
            _ = try? await pool.channel("prices").data(request, from: endpoint)
        }

        let usage = await pool.usage(of: ProviderEndpoints.coinGeckoAllowance(url, apiKey: "key"))
        #expect(await server.log.count == 2)
        #expect(usage?.used == 1)
        #expect(usage?.credits == 10_000)
        await server.stop()
    }

    // MARK: - Etherscan

    @Test func aSpentFreePoolPausesItsChainUntilTheStatedReset() async throws {
        let server = TestServer { request in
            request.path.contains("chainid=8453")
                ? .etherscanRefusal("Free API limit reached for this chain. Resets 2100-01-02 03:04:05 UTC")
                : TestReply(body: #"{"status":"1","message":"OK","result":[]}"#)
        }

        let url = try await server.start()
        let channel = RequestPool(storage: .none).channel("history")

        func ask(_ chainId: UInt64) async throws {
            let request = URLRequest(url: url.appending(query: ["chainid": String(chainId)]))
            let endpoint = ProviderEndpoints.etherscan(url, apiKey: "key", chainId: chainId)

            // Otherwise a caller waits a minute for even the longest pause.
            _ = try await channel.run("history", priority: .polling, pauseLimit: .seconds(5)) {
                try await channel.data(request, from: endpoint)
            }
        }

        let reset = try Date("2100-01-02T03:04:05Z", strategy: .iso8601)

        // The second is refused here, without asking again.
        for _ in 0 ..< 2 {
            do {
                try await ask(8_453)
                Issue.record("expected a refusal")
            } catch {
                #expect(error.isRateLimited)
                #expect(error.quotaResumesAt == reset)
            }
        }

        try await ask(1)
        #expect(await server.log.count == 2)
        await server.stop()
    }

    @Test func etherscansRateRefusalIsRepeatedRatherThanReturned() async throws {
        let refusals = Refusals(1)
        let server = TestServer { _ in
            await refusals.take()
                ? .etherscanRefusal()
                : TestReply(body: #"{"status":"1","message":"OK","result":"1"}"#)
        }

        let url = try await server.start()
        let endpoint = ProviderEndpoints.etherscan(url, apiKey: "key", chainId: 1)

        // An unstated pause after a refusal lasts 30 s.
        let reply = try await RequestPool(storage: .none).channel("history")
            .data(URLRequest(url: url), from: endpoint)

        #expect(reply.range(of: Data("OK".utf8)) != nil)
        #expect(await server.log.count == 2)
        await server.stop()
    }

    // MARK: - Hyperliquid

    @Test func hyperliquidQueriesAreChargedTheirWeight() async throws {
        let weights: [HyperliquidRequest] = [
            .allPerpMetas,
            .perpDexs,
            .spotMetaAndAssetCtxs,
            .userAbstraction(user: "0x1"),
            .userVaultEquities(user: "0x1"),
            .spotClearinghouseState(user: "0x1"),
            .delegatorSummary(user: "0x1")
        ]

        // 122 units in all against 100 at once, plus 5 for replies that bunch up, and 10 a second.
        let server = TestServer(limits: [TestServer.Limit(perSecond: 10, burst: 105) { request in
            request.body.range(of: Data("learinghouseState".utf8)) == nil ? 20 : 2
        }]) { _ in TestReply(body: "{}") }

        let client = try await LiveHyperliquidInfoClient(baseURL: server.start())
        let started = ContinuousClock.now

        try await withOwnRequestPool {
            try await withThrowingTaskGroup(of: Void.self) { group in
                for request in weights {
                    group.addTask { _ = try await client.data(request, network: .mainnet) }
                }

                try await group.waitForAll()
            }
        }

        #expect(await server.log.count == weights.count)
        #expect(await server.log.allSatisfy { !$0.isRefused })
        #expect(started.duration(to: .now) > .seconds(2))
        await server.stop()
    }
}

private actor Refusals {
    private var left: Int

    init(_ count: Int) {
        left = count
    }

    func take() -> Bool {
        left -= 1
        return left >= 0
    }
}
