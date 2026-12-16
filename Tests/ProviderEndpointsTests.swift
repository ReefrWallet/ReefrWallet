// The quotas of the web APIs the app calls itself, against a server that enforces them (ADR-085).

import Foundation
import RequestPool
import RequestPoolTestServer
import Testing
import WalletKit
@testable import ReefrWallet

@Suite(.timeLimit(.minutes(1)))
struct ProviderEndpointsTests {
    // MARK: - Servers shared with WalletKit

    enum Caller: CaseIterable {
        case app, node
    }

    /// One server that has NFT metadata and is an RPC node, whichever comes first.
    @Test(arguments: [[Caller.app, .node], [.node, .app]])
    func metadataAndNodeRequestsToOneServerDontDependOnTheirOrder(order: [Caller]) async throws {
        // Without Multicall3, balances are asked for in a batch.
        let server = TestServer { request in
            switch request.rpcCallCount {
            case 0: TestReply(body: "{}")
            case 2...: .rpcResult(#""0x1""#, to: request)
            default: .rpcError(code: -32_000, message: "execution reverted", to: request)
            }
        }

        let url = try await server.start()
        let channel = RequestPool(storage: .none).channel("test")
        let client = EthereumRPCClient(endpoint: url, chainId: 1)
        let owner = try EthereumAddress(string: "0x" + String(repeating: "1", count: 40))
        let tokens = try ["2", "3"].map { try EthereumAddress(string: "0x" + String(repeating: $0, count: 40)) }

        for caller in order {
            switch caller {
            case .app:
                _ = try await channel.data(URLRequest(url: url), from: ProviderEndpoints.anyHost(url))
            case .node:
                let balances = try await channel.run("balances", priority: .balances) {
                    try await client.erc20Balances(tokens: tokens, owner: owner)
                }

                #expect(balances.count == 2)
            }
        }

        await server.stop()
    }

    /// The scope of a server is the same for every kind of request, so the first one can't set another rate.
    @Test(arguments: [
        "https://arbitrum-sepolia.blockscout.com",
        "https://arbitrum.blockscout.com",
        "https://eth-sepolia.blockscout.com",
        "https://eth.blockscout.com"
    ])
    func everyRequestToAKnownBlockscoutKeepsItsRate(string: String) throws {
        let url = try #require(URL(string: string))
        let scope = ProviderEndpoints.blockscout(url).rateScope

        #expect(ProviderEndpoints.anyHost(url).rateScope == scope)
        #expect(scope.policy.limit?.perSecond == 2)
    }

    @Test(arguments: [[true, false], [false, true]])
    func aKnownRateHoldsWhicheverRequestComesFirst(order: [Bool]) async throws {
        let url = try #require(URL(string: "https://eth.blockscout.com"))
        let channel = RequestPool(storage: .none).channel("test")
        let started = ContinuousClock.now

        // Nothing is sent: only the scheduler's answer to the endpoints matters.
        for isBlockscout in order + order {
            let endpoint = isBlockscout ? ProviderEndpoints.blockscout(url) : ProviderEndpoints.anyHost(url)
            // swiftlint:disable:next final_class
            try await channel.perform(on: endpoint, classify: { _ in .lost }, operation: {})
        }

        // Four requests at 2 a second, the first at once.
        #expect(started.duration(to: .now) > .milliseconds(1_400))
    }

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
