import Foundation
import RequestPool
import SwiftData
import Testing
import WalletKit
@testable import ReefrWallet

@Suite(.serialized, .timeLimit(.minutes(1)))
struct TokenPriceSchedulerTests {
    @Test func pricesHeldAndNativeTokensThenWaitsUntilTheyAreStale() async throws {
        let fixture = try await Fixture(source: ScriptedPriceSource { _ in 2 })

        #expect(await fixture.scheduler.updateDueTokens() == TokenPriceScheduler.idleDelay)

        let tokens = try await fixture.tokens()
        let held = try #require(tokens.first { $0.address == heldTokenAddress })
        let native = try #require(tokens.first { $0.isNativeToken })
        let unheld = try #require(tokens.first { $0.address == unheldTokenAddress })

        for token in [held, native] {
            #expect(token.priceSourceId == ScriptedPriceSource.id)
            #expect(token.usdPrice == 2)
            #expect(token.priceUpdatedAt != nil)
            #expect(!token.hasPriceFetchError)
        }

        #expect(unheld.priceUpdatedAt == nil)
        #expect(try await fixture.dueAddresses(after: 0).isEmpty)
        #expect(try await fixture.dueAddresses(after: TokenPriceScheduler.refreshInterval + 1).count == 2)
    }

    @Test func failedFetchIsStampedAndRetriedLater() async throws {
        let fixture = try await Fixture(source: ScriptedPriceSource { _ in throw TestError.failed })

        _ = await fixture.scheduler.updateDueTokens()

        let held = try #require(try await fixture.tokens().first { $0.address == heldTokenAddress })
        #expect(held.hasPriceFetchError)
        #expect(held.priceUpdatedAt != nil)
        #expect(held.usdPrice == nil)
        #expect(try await fixture.dueAddresses(after: TokenPriceScheduler.refreshInterval + 1).isEmpty)
        #expect(try await fixture.dueAddresses(after: TokenPriceScheduler.failureRetryInterval + 1).count == 2)
    }

    @Test func failedFetchForgetsTheSourceButKeepsThePrice() async throws {
        let isFailing = Flag(false)

        let fixture = try await Fixture(source: ScriptedPriceSource { _ in
            guard !isFailing.value else {
                throw TestError.failed
            }

            return 3
        })

        _ = await fixture.scheduler.updateDueTokens()
        isFailing.value = true
        let later = Date.now.addingTimeInterval(TokenPriceScheduler.refreshInterval + 1)
        _ = await fixture.scheduler.updateDueTokens(now: later)

        let held = try #require(try await fixture.tokens().first { $0.address == heldTokenAddress })
        #expect(held.hasPriceFetchError)
        #expect(held.priceSourceId == nil)
        #expect(held.usdPrice == 3)
    }

    @Test func staleTokensAreOrderedOldestFirst() async throws {
        let fixture = try await Fixture(source: ScriptedPriceSource { token in
            guard token.isNativeToken else {
                throw TestError.failed
            }

            return 1
        })

        _ = await fixture.scheduler.updateDueTokens()

        let expected = try await fixture.tokens()
            .filter { $0.priceUpdatedAt != nil }
            .sorted { ($0.priceUpdatedAt ?? .distantPast) < ($1.priceUpdatedAt ?? .distantPast) }
            .map(\.address)

        #expect(expected.count == 2)
        #expect(try await fixture.dueAddresses(after: TokenPriceScheduler.failureRetryInterval + 1) == expected)
    }

    @Test func aTokenWhoseSourcesAreBusyIsAskedForAgainAfterGrowingDelays() async throws {
        let source = BusySource()
        let fixture = try await Fixture(source: source)
        let start = Date.now

        // Asked at 0 s, 30 s and 90 s; a round in between asks nothing.
        for (offset, requests) in [(0, 1), (29, 1), (30, 2), (89, 2), (90, 3)] {
            _ = await fixture.scheduler.updateDueTokens(now: start.addingTimeInterval(TimeInterval(offset)))
            #expect(source.requests == requests, "at \(offset) s")
        }

        // The tokens are still due, and nothing was held against them.
        #expect(try await fixture.tokens().allSatisfy { !$0.hasPriceFetchError })
        #expect(try await fixture.dueAddresses(after: 0).count == 2)

        source.error = nil
        _ = await fixture.scheduler.updateDueTokens(now: start.addingTimeInterval(210))
        #expect(try await fixture.tokens().first { $0.isNativeToken }?.usdPrice == 1)
    }

    @Test func aStatedPauseIsWaitedForButNoLongerThanTenMinutes() async throws {
        let start = Date.now
        let source = BusySource()
        let fixture = try await Fixture(source: source)
        source.error = TransportError.throttled(end: .at(start.addingTimeInterval(120)))

        _ = await fixture.scheduler.updateDueTokens(now: start)
        _ = await fixture.scheduler.updateDueTokens(now: start.addingTimeInterval(119))
        #expect(source.requests == 1)

        source.error = TransportError.throttled(end: .at(start.addingTimeInterval(86_400)))
        _ = await fixture.scheduler.updateDueTokens(now: start.addingTimeInterval(121))
        _ = await fixture.scheduler.updateDueTokens(now: start.addingTimeInterval(720))
        #expect(source.requests == 2)
        _ = await fixture.scheduler.updateDueTokens(now: start.addingTimeInterval(722))
        #expect(source.requests == 3)
    }

    @Test func aProviderOutageKeepsTokensDueAndDefersThem() async throws {
        let source = BusySource()
        source.error = TransportError.status(.stub(503))
        let fixture = try await Fixture(source: source)

        #expect(await fixture.scheduler.updateDueTokens() == TokenPriceScheduler.idleDelay)
        _ = await fixture.scheduler.updateDueTokens()

        #expect(source.requests == 1)
        #expect(try await fixture.tokens().allSatisfy { !$0.hasPriceFetchError })
        #expect(try await fixture.dueAddresses(after: 0).count == 2)
    }

    @Test func aTokenWithAHealthySourceIsPricedWhileAnothersIsPaused() async throws {
        let fixture = try await Fixture(source: ScriptedPriceSource { token in
            guard token.isNativeToken else {
                throw TransportError.throttled()
            }

            return 1
        })

        _ = await fixture.scheduler.updateDueTokens()

        let tokens = try await fixture.tokens()
        #expect(tokens.first { $0.isNativeToken }?.priceUpdatedAt != nil)
        #expect(tokens.first { $0.address == heldTokenAddress }?.priceUpdatedAt == nil)
    }

    @Test func deferredTokensLeaveTheirPlacesInTheBatch() async throws {
        let fixture = try await Fixture(source: ScriptedPriceSource { _ in 1 })

        func due(excluding excluded: Set<PersistentIdentifier> = []) async throws -> [TokenPriceRequest] {
            try await fixture.databaseService.fetchTokensDueForPriceUpdate(
                now: .now,
                refreshInterval: TokenPriceScheduler.refreshInterval,
                failureRetryInterval: TokenPriceScheduler.failureRetryInterval,
                limit: 1,
                excluding: excluded
            )
        }

        let first = try #require(try await due().first)
        let firstId = try #require(first.tokenId)
        let second = try #require(try await due(excluding: [firstId]).first)

        #expect(first.tokenId != second.tokenId)
    }

    // MARK: Monthly calls

    @Test func theRefreshIntervalMakesTheRemainingCallsLast() {
        let now = Date.now
        let renewal = now.addingTimeInterval(10 * 86_400)

        func interval(calls: Int, remaining: Int) -> TimeInterval {
            CoinGeckoPriceSource.refreshInterval(calls: calls, remaining: remaining, renewal: renewal, now: now)
        }

        // 864,000 s left.
        #expect(interval(calls: 1, remaining: 1_000) == 864)
        #expect(interval(calls: 5, remaining: 1_000) == 4_320)
        // Plenty left: the usual five minutes are longer.
        #expect(interval(calls: 1, remaining: 10_000) < TokenPriceScheduler.refreshInterval)
        #expect(interval(calls: 1, remaining: 0) == 864_000)
    }

    @Test func aStretchedIntervalAppliesOnlyToTheSourceItIsFor() async throws {
        let fixture = try await Fixture(source: ScriptedPriceSource { _ in 1 })
        _ = await fixture.scheduler.updateDueTokens()

        func due(_ intervals: [String: TimeInterval]) async throws -> Int {
            try await fixture.databaseService.fetchTokensDueForPriceUpdate(
                now: .now.addingTimeInterval(TokenPriceScheduler.refreshInterval + 1),
                refreshInterval: TokenPriceScheduler.refreshInterval,
                failureRetryInterval: TokenPriceScheduler.failureRetryInterval,
                limit: 10,
                sourceIntervals: intervals
            ).count
        }

        #expect(try await due([ScriptedPriceSource.id: 3_600]) == 0)
        #expect(try await due(["other": 3_600]) == 2)
    }
}

private let heldTokenAddress = "0x2::held::HELD"
private let unheldTokenAddress = "0x2::unheld::UNHELD"

private struct Fixture {
    static let blockchain = Blockchain.sui(.testnet)

    let databaseService: DatabaseService
    let scheduler: TokenPriceScheduler

    init(source: any PriceSource) async throws {
        databaseService = try makeDatabaseService()

        let keyStore = try await databaseService.watchOnlyKeyStore()

        var account = try Account(
            address: "0x0000000000000000000000000000000000000000000000000000000000000001",
            blockchain: Self.blockchain,
            derivationPath: nil,
            keyStoreId: #require(keyStore.id),
            name: "Price Test"
        )

        account.id = try await databaseService.insertAccount(account, keyStore: keyStore)

        let held = Self.makeToken(address: heldTokenAddress)
        _ = try await databaseService.insertToken(held, blockchain: Self.blockchain)
        try await databaseService.saveBalance(Balance(account: account, amount: 25, token: held, usdValue: nil))
        let unheld = Self.makeToken(address: unheldTokenAddress)
        _ = try await databaseService.insertToken(unheld, blockchain: Self.blockchain)

        scheduler = TokenPriceScheduler(
            databaseService: databaseService,
            priceService: TokenPriceService(databaseService: databaseService, sources: [source])
        )
    }

    func dueAddresses(after interval: TimeInterval) async throws -> [String?] {
        try await databaseService.fetchTokensDueForPriceUpdate(
            now: .now.addingTimeInterval(interval),
            refreshInterval: TokenPriceScheduler.refreshInterval,
            failureRetryInterval: TokenPriceScheduler.failureRetryInterval,
            limit: TokenPriceScheduler.batchSize
        ).map(\.token.address)
    }

    func tokens() async throws -> [Token] {
        try await databaseService.fetchTokens(blockchain: Self.blockchain)
    }

    static func makeToken(address: String) -> Token {
        Token(
            address: address,
            blockchain: Self.blockchain,
            coinGeckoId: nil,
            decimalsCount: 9,
            imageURL: nil,
            isHidden: false,
            isIncludedInBalance: true,
            isNativeToken: false,
            isWhitelisted: true,
            name: address,
            symbol: address,
            usdPrice: nil
        )
    }
}

private final class Flag: @unchecked Sendable {
    var value: Bool

    init(_ value: Bool) {
        self.value = value
    }
}

/// Refuses until `error` is cleared, counting the requests.
private final class BusySource: PriceSource, @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    private var failure: (any Swift.Error)? = TransportError.throttled()

    let id = "busy"

    var error: (any Swift.Error)? {
        get { lock.withLock { failure } }
        set { lock.withLock { failure = newValue } }
    }

    var requests: Int {
        lock.withLock { count }
    }

    func usdPrice(_ token: Token, rpcURL _: URL) async throws -> Decimal? {
        try lock.withLock {
            count += 1

            if let failure {
                throw failure
            }

            return 1
        }
    }
}

private struct ScriptedPriceSource: PriceSource {
    static let id = "scripted"

    let price: @Sendable (Token) throws -> Decimal?

    var id: String {
        Self.id
    }

    func usdPrice(_ token: Token, rpcURL _: URL) async throws -> Decimal? {
        try price(token)
    }
}

private enum TestError: Swift.Error {
    case failed
}
