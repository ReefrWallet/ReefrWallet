import Foundation
import RequestPool
import RequestPoolTestServer
import Testing
import WalletKit
@testable import ReefrWallet

@Suite(.timeLimit(.minutes(1)))
struct SyncStatusTests {
    private struct Failure: LocalizedError {
        var errorDescription: String? { "It broke" }
    }

    private let pool = RequestPool(storage: .none)

    private var channel: RequestChannel {
        pool.channel("account")
    }

    private func fail(_ activity: Activity, with error: any Error = Failure()) async {
        try? await channel.run(activity) {
            throw error
        }
    }

    // MARK: - Activities

    @Test func everyActivityIsFoundByItsName() {
        #expect(Set(Activity.allCases.map(\.name)).count == Activity.allCases.count)

        for activity in Activity.allCases {
            #expect(Activity(name: activity.name) == activity)
        }
    }

    @Test func aChannelWithoutFinishedWorkIsPending() {
        #expect(SyncStatus(channel.status).state == .pending)
    }

    @Test func finishedWorkIsCurrent() async {
        await channel.run(.staking) {}
        await channel.run(.balances) {}

        let status = SyncStatus(channel.status)
        #expect(status.state == .current)
        #expect(status.activities.map(\.topic) == [.balances, .staking])
        #expect(status.activities.allSatisfy { $0.updatedAt != nil })
    }

    @Test func aFailureShowsUntilALaterRunSucceeds() async {
        await fail(.staking)

        let failed = SyncStatus(channel.status)
        #expect(failed.state == .failed)
        #expect(failed.activities.first?.failure == .init(isBusy: false, message: "It broke"))

        await channel.run(.staking) {
            #expect(SyncStatus(channel.status).state == .updating)
        }

        #expect(SyncStatus(channel.status).state == .current)
    }

    @Test func aBusyProviderLimitsRatherThanFails() async {
        await fail(.balances, with: BlockchainClientError.quotaExceeded(code: 429, message: "", retryAfter: nil))
        #expect(SyncStatus(channel.status).state == .limited)
    }

    @Test func balancesFailOnlyBusilyIfEveryRequestDid() {
        let busy = BlockchainClientError.quotaExceeded(code: 429, message: "", retryAfter: nil)
        #expect(PartialBalanceUpdateError(errors: [busy, busy]).isProviderBusy)
        #expect(!PartialBalanceUpdateError(errors: [busy, Failure()]).isProviderBusy)
    }

    // MARK: - Balances

    @Test func updatingSomeBalancesNeitherHidesAFailedRefreshNorDatesIt() async throws {
        await fail(.balances)
        await channel.run(.changedBalances) {}

        let balances = try #require(SyncStatus(channel.status).activities.first)
        #expect(balances.failure != nil)
        #expect(balances.updatedAt == nil)
    }

    @Test func refreshingEveryBalanceMakesUpForAFailedUpdateOfSome() async {
        await fail(.changedBalances)
        #expect(SyncStatus(channel.status).state == .failed)

        await channel.run(.balances) {}
        #expect(SyncStatus(channel.status).state == .current)

        await fail(.changedBalances)
        #expect(SyncStatus(channel.status).state == .failed)
    }

    // MARK: - Transactions

    @Test func waitingForTransactionsIsNotAnUpdate() async {
        await channel.run(.watching) {
            await channel.run(.transactions) {
                #expect(SyncStatus(channel.status).state == .pending)
            }

            #expect(SyncStatus(channel.status).state == .current)
        }
    }

    @Test func checkingAgainDoesNotHideAFailedCheck() async {
        await fail(.transactions)

        await channel.run(.transactions) {
            #expect(SyncStatus(channel.status).state == .failed)
        }
    }

    // MARK: - Servers

    @Test(arguments: [
        ("https://api.example", "api.example"),
        ("https://api.example REST", "api.example"),
        ("https://api.example:8545#1a2b", "api.example"),
        ("https://api.example day#1a2b", "api.example"),
        ("grpc://node.example:443", "node.example"),
        ("blockfrost-address", "blockfrost.io")
    ])
    func hostsHaveNoKeysOrSchemes(name: String, host: String) {
        #expect(SyncServer.host(in: name) == host)
    }

    @Test func aServerOnlyHoldsBackWorkThatWaitsForIt() {
        let history = SyncActivity(topic: .history, failure: nil, finishedRequests: 1, isRunning: true, updatedAt: nil)
        let done = SyncActivity(topic: .balances, failure: nil, finishedRequests: 1, isRunning: false, updatedAt: .now)
        let paused = SyncServer(host: "a", problem: .paused(until: nil))
        let slowed = SyncServer(host: "a", problem: .slowed)

        #expect(SyncStatus.state(of: [history, done], servers: [paused], isQueued: false) == .limited)
        #expect(SyncStatus.state(of: [history, done], servers: [slowed], isQueued: true) == .limited)
        #expect(SyncStatus.state(of: [history, done], servers: [slowed], isQueued: false) == .updating)
        #expect(SyncStatus.state(of: [done], servers: [paused, slowed], isQueued: false) == .current)
        #expect(SyncStatus.state(of: [done], servers: [paused], isQueued: true) == .limited)
    }

    @Test func aRefusingServerShowsUntilItRecovers() async throws {
        let refusals = RefusalCount()
        let server = TestServer { _ in
            await refusals.next() == 1 ? .throttled(retryAfter: 2) : .ok
        }

        let url = try await server.start()
        let channel = channel
        let pool = pool

        let request = Task {
            try await channel.run(.history) {
                _ = try await channel.send(URLRequest(url: url), to: RequestEndpoint(url: url))
            }
        }

        while channel.status.limits.isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }

        let status = SyncStatus(channel.status)
        #expect(status.state == .limited)
        #expect(status.servers.map(\.host) == ["127.0.0.1"])
        #expect(AppSyncStatus(pool.status).state == .limited)

        try await request.value
        #expect(SyncStatus(channel.status).state == .current)
        await server.stop()
    }

    // MARK: - App

    @Test func theAppListsAccountsApartFromPrices() async {
        await channel.run(.balances) {}
        try? await pool.channel("other").run(.staking) {
            throw Failure()
        }

        await pool.channel(RequestChannel.market.name).run(.prices) {}

        let status = AppSyncStatus(pool.status)
        #expect(status.accounts == ["account": .current, "other": .failed])
        #expect(status.market.map(\.topic) == [.prices])
        #expect(status.state == .failed)
    }
}

private actor RefusalCount {
    private var value = 0

    func next() -> Int {
        value += 1
        return value
    }
}
