// A transaction is saved before it is sent, and its entry goes only if the network definitely didn't take it (ADR-085).

import Foundation
import RequestPool
import RequestPoolTestServer
import SwiftData
import Testing
import WalletKit
@testable import ReefrWallet

@Suite(.timeLimit(.minutes(1)))
struct TransactionSendTests {
    // MARK: - Outcomes

    @Test func anAcceptedSendIsKeptUnderItsOfflineIdentifier() async throws {
        let fixture = try await SendFixture.make { SendTestNode.accepting($1) }
        defer { stop(fixture) }

        let sent = try await fixture.send()

        #expect(sent == SentTransaction(identifier: fixture.identifier))
        #expect(await fixture.node.accepted == [fixture.identifier])
        #expect(try await fixture.history().map(\.identifier) == [fixture.identifier])
        #expect(try await fixture.history().first?.status == .broadcast)
    }

    @Test func theEntryIsSavedBeforeTheNodeHearsOfTheTransaction() async throws {
        let fixture = try await SendFixture.make { SendTestNode.accepting($1).delayed(by: .seconds(1)) }
        defer { stop(fixture) }

        async let sent = fixture.send()
        try await fixture.waitForAttempts(1)

        #expect(try await fixture.history().map(\.identifier) == [fixture.identifier])
        #expect(try await !sent.isOutcomeUnknown)
    }

    @Test func nothingIsSentIfTheEntryCannotBeSaved() async throws {
        let fixture = try await SendFixture.make { SendTestNode.accepting($1) }
        defer { stop(fixture) }
        var unsaved = fixture.account
        unsaved.id = nil

        do {
            _ = try await fixture.service.sendTransaction(fixture.transaction, fixture.signature, account: unsaved)
            Issue.record("expected a failure")
        } catch {
            guard case .notSent = error else {
                Issue.record("expected notSent, got \(error)")
                return
            }
        }

        #expect(await fixture.node.attempts == 0)
    }

    @Test func aRejectedSendLeavesNoEntry() async throws {
        let fixture = try await SendFixture.make { SendTestNode.rejecting($1) }
        defer { stop(fixture) }

        await expect(.rejected, fixture) { try await fixture.send() }

        #expect(try await fixture.history().isEmpty)
    }

    /// What follows an ambiguous first attempt. Only the duplicate proves that it landed.
    enum Aftermath: CaseIterable {
        case dropped, rejected, throttled

        func reply(to request: TestRequest) -> TestReply {
            switch self {
            case .dropped: .dropped
            case .rejected: SendTestNode.rejecting(request)
            case .throttled: .throttled(retryAfter: 1)
            }
        }
    }

    @Test(arguments: Aftermath.allCases)
    func aSendThatMayHaveLandedIsKeptWhateverFollows(aftermath: Aftermath) async throws {
        let fixture = try await SendFixture.make { attempt, request in
            attempt == 1 ? .unavailable(retryAfter: 1) : aftermath.reply(to: request)
        }

        defer { stop(fixture) }

        let sent = try await fixture.send()

        #expect(sent == SentTransaction(identifier: fixture.identifier, isOutcomeUnknown: true))
        #expect(await fixture.node.attempts > 1)
        #expect(try await fixture.history().map(\.identifier) == [fixture.identifier])
    }

    @Test func aDuplicateReplyAfterAnAmbiguousAttemptMeansAccepted() async throws {
        let fixture = try await SendFixture.make { attempt, request in
            attempt == 1
                ? .unavailable(retryAfter: 1)
                : SendTestNode.rejecting(request, message: "This transaction has already been processed")
        }

        defer { stop(fixture) }

        #expect(try await fixture.send() == SentTransaction(identifier: fixture.identifier))
        #expect(try await fixture.history().count == 1)
    }

    @Test func aRejectedRepeatKeepsTheEntryOfAnEarlierSend() async throws {
        let fixture = try await SendFixture.make { SendTestNode.rejecting($1) }
        defer { stop(fixture) }
        _ = try await fixture.databaseService.insertBroadcastPlaceholder(
            identifier: fixture.identifier,
            for: fixture.account
        )

        await expect(.rejected, fixture) { try await fixture.send() }

        #expect(try await fixture.history().count == 1)
    }

    // MARK: - Cancellation

    @Test func cancellingInTheQueueRemovesTheEntry() async throws {
        let fixture = try await SendFixture.make { SendTestNode.accepting($1) }
        let busy = try await holdSlots(of: fixture)
        defer {
            busy.cancel()
            stop(fixture)
        }

        let send = Task { try await fixture.send() }
        try await waitForEntry(in: fixture)
        send.cancel()

        await expect(.notSent, fixture) { try await send.value }
        #expect(try await fixture.history().isEmpty)
        #expect(await fixture.node.attempts == 0)
    }

    @Test func cancellingInACooldownRemovesTheEntry() async throws {
        let fixture = try await SendFixture.make { SendTestNode.accepting($1) }
        defer { stop(fixture) }
        await pause(fixture)

        let send = Task { try await fixture.send() }
        try await waitForEntry(in: fixture)
        send.cancel()

        await expect(.notSent, fixture) { try await send.value }
        #expect(try await fixture.history().isEmpty)
        #expect(await fixture.node.attempts == 0)
    }

    @Test func aCooldownTooLongToWaitForRemovesTheEntry() async throws {
        let fixture = try await SendFixture.make { SendTestNode.accepting($1) }
        defer { stop(fixture) }
        await pause(fixture)

        await expect(.notSent, fixture) { try await fixture.send(pauseLimit: .milliseconds(100)) }

        #expect(try await fixture.history().isEmpty)
        #expect(await fixture.node.attempts == 0)
    }

    @Test func cancellingOnceTheRequestIsOutKeepsTheEntry() async throws {
        let fixture = try await SendFixture.make { SendTestNode.accepting($1).delayed(by: .seconds(5)) }
        defer { stop(fixture) }

        let send = Task { try await fixture.send() }
        try await fixture.waitForAttempts(1)
        send.cancel()

        #expect(try await send.value.isOutcomeUnknown)
        #expect(try await fixture.history().map(\.identifier) == [fixture.identifier])
    }

    @Test func cancellingBetweenAttemptsKeepsTheEntry() async throws {
        let fixture = try await SendFixture.make { _, _ in .unavailable(retryAfter: 30) }
        defer { stop(fixture) }

        let send = Task { try await fixture.send() }
        try await fixture.waitForAttempts(1)
        try await Task.sleep(for: .milliseconds(200))
        send.cancel()

        #expect(try await send.value.isOutcomeUnknown)
        #expect(await fixture.node.attempts == 1)
        #expect(try await fixture.history().count == 1)
    }

    // MARK: - Overlapping sends

    /// The first send created the entry, and the second relies on it.
    @Test(arguments: [false, true])
    func aRefusedSendKeepsTheEntryOfTheNextOne(isSecondDropped: Bool) async throws {
        let fixture = try await SendFixture.make { attempt, request in
            switch attempt {
            case 1: SendTestNode.rejecting(request).delayed(by: .milliseconds(500))
            case _ where isSecondDropped: .dropped
            default: SendTestNode.accepting(request)
            }
        }

        defer { stop(fixture) }

        let first = Task { try await fixture.send() }
        try await fixture.waitForAttempts(1)
        let second = Task { try await fixture.send() }

        await expect(.rejected, fixture) { try await first.value }
        #expect(try await second.value.isOutcomeUnknown == isSecondDropped)
        #expect(try await fixture.history().map(\.identifier) == [fixture.identifier])
    }

    @Test func aCancelledSendKeepsTheEntryOfTheNextOne() async throws {
        let fixture = try await SendFixture.make { SendTestNode.accepting($1) }
        let busy = try await holdSlots(of: fixture)
        defer { stop(fixture) }

        let first = Task { try await fixture.send() }
        try await waitForEntry(in: fixture)
        let second = Task { try await fixture.send() }
        try await Task.sleep(for: .milliseconds(200))

        first.cancel()
        await expect(.notSent, fixture) { try await first.value }
        busy.cancel()

        #expect(try await second.value == SentTransaction(identifier: fixture.identifier))
        #expect(try await fixture.history().map(\.identifier) == [fixture.identifier])
    }

    @Test func cancellingASendThatWaitsForAnotherSendsNothing() async throws {
        let fixture = try await SendFixture.make { SendTestNode.accepting($1).delayed(by: .seconds(1)) }
        defer { stop(fixture) }

        let first = Task { try await fixture.send() }
        try await fixture.waitForAttempts(1)
        let second = Task { try await fixture.send() }
        try await Task.sleep(for: .milliseconds(200))
        second.cancel()

        await expect(.notSent, fixture) { try await second.value }
        #expect(try await first.value == SentTransaction(identifier: fixture.identifier))
        #expect(await fixture.node.attempts == 1)
        #expect(try await fixture.history().count == 1)
    }

    @Test func overlappingNFTSendsKeepTheRecordOfTheOneThatMayHaveLanded() async throws {
        let fixture = try await SendFixture.make { attempt, request in
            attempt == 1 ? SendTestNode.rejecting(request).delayed(by: .milliseconds(500)) : .dropped
        }

        defer { stop(fixture) }

        let first = Task { try await sendNFT(fixture) }
        try await fixture.waitForAttempts(1)
        let second = Task { try await sendNFT(fixture) }

        await expect(.rejected, fixture) { try await first.value }
        #expect(try await second.value.isOutcomeUnknown)
        #expect(try await fixture.history().count == 1)

        let records = try await fixture.databaseService.fetchNFTPendingSends(account: fixture.account)
        #expect(records.map(\.txHash) == [fixture.identifier])
    }

    @Test func aRefusedRepeatKeepsTheRecordOfAnEarlierNFTSend() async throws {
        let fixture = try await SendFixture.make { attempt, request in
            attempt == 1 ? SendTestNode.accepting(request) : SendTestNode.rejecting(request)
        }

        defer { stop(fixture) }

        _ = try await sendNFT(fixture)
        await expect(.rejected, fixture) { try await sendNFT(fixture) }

        let records = try await fixture.databaseService.fetchNFTPendingSends(account: fixture.account)
        #expect(records.map(\.txHash) == [fixture.identifier])
        #expect(try await fixture.history().count == 1)
    }

    // MARK: - Restart

    @Test func historySettlesASendWhoseReplyTheAppNeverSaw() async throws {
        let folder = URL.temporaryDirectory.appending(path: "send-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        func openStore() throws -> DatabaseService {
            try makeDatabaseService(configuration: ModelConfiguration(url: folder.appending(path: "wallet.sqlite")))
        }

        let fixture = try await SendFixture.make(databaseService: openStore()) {
            SendTestNode.accepting($1).delayed(by: .seconds(20))
        }

        // The first launch gets no further than waiting for the reply.
        let abandoned = Task { try await fixture.send() }
        try await fixture.waitForAttempts(1)

        let reopened = try openStore()
        let account = try #require(try await reopened.fetchAllAccounts().first)
        let accountId = try #require(account.id)
        #expect(try await reopened.fetchTransactions(accountId: accountId).map(\.status) == [.broadcast])

        let sync = TransactionSyncService(
            balancesService: BalancesService(databaseService: reopened),
            databaseService: reopened
        )

        await sync.start(account)

        while try await reopened.fetchTransactions(accountId: accountId).first?.status != .confirmed {
            try await Task.sleep(for: .milliseconds(50))
        }

        #expect(try await reopened.fetchTransactions(accountId: accountId).map(\.identifier) == [fixture.identifier])
        #expect(await fixture.node.attempts == 1)

        await sync.stop(account)
        abandoned.cancel()
        _ = try? await abandoned.value
        stop(fixture)
    }

    // MARK: - History

    @Test func aScanThatGaveUpOnABusyServerContinuesByItself() async throws {
        let fixture = try await SendFixture.make { SendTestNode.accepting($1) }
        defer { stop(fixture) }
        _ = try await fixture.send()
        // One attempt and three repeats fail; the scan then starts again from its saved position.
        await fixture.node.refuseHistory(times: 4)

        let sync = TransactionSyncService(
            balancesService: BalancesService(databaseService: fixture.databaseService),
            databaseService: fixture.databaseService
        )

        await sync.start(fixture.account)

        while try await fixture.history().first?.status != .confirmed {
            try await Task.sleep(for: .milliseconds(100))
        }

        #expect(await fixture.node.historyRefusals == 0)
        await sync.stop(fixture.account)
    }

    // MARK: - NFTs

    @Test func anNFTSendIsRecordedUntilItIsDefinitelyRefused() async throws {
        for isRefused in [false, true] {
            let fixture = try await SendFixture.make { _, request in
                isRefused ? SendTestNode.rejecting(request) : .dropped
            }

            defer { stop(fixture) }

            let sent = try? await sendNFT(fixture)
            let records = try await fixture.databaseService.fetchNFTPendingSends(account: fixture.account)
            #expect(sent?.isOutcomeUnknown == (isRefused ? nil : true))
            #expect(records.map(\.txHash) == (isRefused ? [] : [fixture.identifier]))
            #expect(try await fixture.history().count == (isRefused ? 0 : 1))
        }
    }

    // MARK: - One pool

    /// Two copies of RequestPool would each have their own channels, limits and `shared`.
    @Test func walletKitSchedulesInTheAppsPool() async throws {
        let fixture = try await SendFixture.make { SendTestNode.accepting($1) }
        defer { stop(fixture) }

        _ = try await fixture.send()

        let send = try #require(await fixture.server.log.first)
        #expect(send.channel == "sender")
        #expect(send.priority == Priority.critical.name)
    }
}

// MARK: - Helpers

private extension TransactionSendTests {
    enum Failure {
        case notSent, rejected
    }

    func expect(
        _ failure: Failure,
        _ fixture: SendFixture,
        sourceLocation: SourceLocation = #_sourceLocation,
        _ send: () async throws -> SentTransaction
    ) async {
        do {
            let sent = try await send()
            Issue.record("expected \(failure), got \(sent)", sourceLocation: sourceLocation)
        } catch let error as BroadcastError {
            switch (failure, error) {
            case (.notSent, .notSent), (.rejected, .rejected): break
            default: Issue.record("expected \(failure), got \(error)", sourceLocation: sourceLocation)
            }
        } catch {
            Issue.record("expected \(failure), got \(error)", sourceLocation: sourceLocation)
        }
    }

    /// Takes every slot of the node's endpoint, the extra ones for submissions included.
    func holdSlots(of fixture: SendFixture) async throws -> Task<Void, Never> {
        let endpoint = endpoint(of: fixture)
        let channel = fixture.pool.channel("busy")

        let task = Task {
            await withTaskGroup(of: Void.self) { group in
                for _ in 0 ..< 8 {
                    group.addTask {
                        _ = try? await channel.withPriority(.critical) {
                            // swiftlint:disable:next final_class
                            try await channel.perform(on: endpoint, classify: { _ in .lost }, operation: {
                                try await Task.sleep(for: .seconds(30))
                            })
                        }
                    }
                }
            }
        }

        while channel.status.running < 8 {
            try await Task.sleep(for: .milliseconds(10))
        }

        return task
    }

    /// Makes the node refuse a request for quota, which pauses it for 30 s.
    func pause(_ fixture: SendFixture) async {
        let endpoint = endpoint(of: fixture)

        // swiftlint:disable:next final_class
        _ = try? await fixture.pool.channel("busy").perform(on: endpoint, classify: { _ in
            .quota(.rate(endpoint.rateScope.id, end: .after(.seconds(30))))
        }, operation: {
            throw URLError(.badServerResponse)
        })
    }

    /// The node as WalletKit's JSON-RPC client sees it: same slots, same scope, same policy.
    func endpoint(of fixture: SendFixture) -> RequestEndpoint {
        RequestEndpoint(
            url: fixture.account.rpcURLOverride ?? Blockchain.solana(.devnet).rpcURL,
            rate: .adaptive(largestCost: 20, oversize: .split)
        )
    }

    /// Sends the transfer as an NFT's.
    func sendNFT(_ fixture: SendFixture) async throws -> SentTransaction {
        let nftService = NFTService(databaseService: fixture.databaseService)
        let record = NFTPendingSend(
            broadcastAt: .now,
            confirmedAt: nil,
            confirmedPosition: nil,
            consumedOutpoints: [],
            expiry: nil,
            expirySlot: nil,
            nftKey: "nft",
            nonce: nil,
            objectVersion: nil,
            quantity: 1,
            quantityBefore: 1,
            state: .broadcast,
            txHash: ""
        )

        return try await fixture.pool.channel("sender").run("send", priority: .interactive) {
            try await nftService.send(
                fixture.transaction,
                signature: fixture.signature,
                record: record,
                account: fixture.account,
                using: fixture.service
            )
        }
    }

    func stop(_ fixture: SendFixture) {
        Task { await fixture.server.stop() }
    }

    func waitForEntry(in fixture: SendFixture) async throws {
        while try await fixture.history().isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }

        // Saved; now let the send reach the queue.
        try await Task.sleep(for: .milliseconds(200))
    }
}
