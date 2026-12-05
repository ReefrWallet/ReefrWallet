import Foundation
import SwiftData
import Synchronization
import Testing
import WalletKit
@testable import ReefrWallet

private let ethereum = DiscoverySeries(blockchain: .evm(.ethereum(.mainnet)), curve: .secp256k1, scriptType: nil)

private func discovered(_ index: Int, series: DiscoverySeries = ethereum) throws -> DiscoveredAccount {
    DiscoveredAccount(
        series: series,
        candidate: DiscoveryCandidate(
            address: "0x\(String(repeating: "\(index % 10)", count: 40))",
            index: index,
            path: try DerivationPath(string: "m/44'/60'/0'/0/\(index)"),
            publicKey: nil
        )
    )
}

// MARK: - Adding

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct DiscoveredAccountInsertTests {
    private let accountService: AccountService
    private let databaseService: DatabaseService
    private let keyStore: KeyStore

    init() async throws {
        databaseService = try makeDatabaseService()
        accountService = AccountService(databaseService: databaseService)
        keyStore = try await makeLocalKeyStore(databaseService: databaseService)
    }

    @Test func accountsAreNamedByIndexAndCommittedTogether() async throws {
        let insertion = try await accountService.addDiscoveredAccounts(
            [try discovered(0), try discovered(3)],
            keyStore: keyStore
        )

        #expect(insertion.inserted.map(\.name) == ["Ethereum #1", "Ethereum #4"])
        #expect(insertion.inserted.allSatisfy { $0.id != nil })
        #expect(try await databaseService.fetchAccounts(keyStoreId: try #require(keyStore.id)).count == 2)
    }

    @Test func takenPathsAreSkippedInsideTheTransaction() async throws {
        _ = try await accountService.addDiscoveredAccounts([try discovered(0)], keyStore: keyStore)

        let insertion = try await accountService.addDiscoveredAccounts(
            [try discovered(0), try discovered(1), try discovered(1)],
            keyStore: keyStore
        )

        #expect(insertion.inserted.map(\.derivationPath?.string) == ["m/44'/60'/0'/0/1"])
        #expect(insertion.skipped.count == 2)
    }
}

// MARK: - Indexer evidence

/// Serves fixed history pages.
private struct FakeHistorySource: TransactionHistorySource {
    let pages: [BlockchainTransactionPage]

    func supports(_ account: ReefrWallet.Account) -> Bool {
        true
    }

    func transactionHistory(
        account: ReefrWallet.Account,
        request: BlockchainTransactionHistoryRequest
    ) async throws -> BlockchainTransactionPage {
        let index = request.cursor.map { Int($0.first ?? 0) } ?? 0
        return pages[min(index, pages.count - 1)]
    }
}

@Suite(.timeLimit(.minutes(1)))
struct AccountActivityCheckerTests {
    private let keyStoreId: PersistentIdentifier

    init() async throws {
        keyStoreId = try #require(try await makeLocalKeyStore(databaseService: try makeDatabaseService()).id)
    }

    private func emptyPage(next: UInt8?) -> BlockchainTransactionPage {
        BlockchainTransactionPage(
            transactions: [],
            nextCursor: next.map { Data([$0]) },
            reachedBoundary: next == nil,
            head: nil
        )
    }

    @Test func emptyPagesWithAContinuationAreInconclusive() async throws {
        let source = FakeHistorySource(pages: (1...5).map { emptyPage(next: UInt8($0)) })
        let checker = AccountActivityChecker(keyStoreId: keyStoreId, historySources: [source])

        let evidence = try await checker.indexerEvidence("0x00", on: .evm(.ethereum(.mainnet)), source: source)

        #expect(evidence == .inconclusive)
    }

    @Test func anEmptyFinalPageIsUnused() async throws {
        let source = FakeHistorySource(pages: [emptyPage(next: 1), emptyPage(next: nil)])
        let checker = AccountActivityChecker(keyStoreId: keyStoreId, historySources: [source])

        #expect(try await checker.indexerEvidence("0x00", on: .evm(.ethereum(.mainnet)), source: source) == .unused)
    }

    @Test func chunksRunConcurrentlyAndKeepTheOrder() async throws {
        let running = Mutex((now: 0, peak: 0))

        let output = try await AccountActivityChecker.inChunks(Array(0..<7), count: 4) { chunk in
            running.withLock { $0.now += 1; $0.peak = max($0.peak, $0.now) }
            // Later chunks finish first.
            try await Task.sleep(for: .milliseconds(40 - 10 * (chunk[0] / 2)))
            running.withLock { $0.now -= 1 }
            return chunk.map { $0 * 10 }
        }

        #expect(output == [0, 10, 20, 30, 40, 50, 60])
        #expect(running.withLock(\.peak) == 4)
    }

    @Test func chainsWithoutAnIndexerNoteTheirLimit() {
        let checker = AccountActivityChecker(keyStoreId: keyStoreId, historySources: [])

        #expect(checker.coverageLimit(of: .evm(.base(.mainnet))) != nil)
        #expect(checker.coverageLimit(of: .ton(.mainnet)) == nil)
    }
}

// MARK: - Model

/// Answers a fixed set of used EVM indices.
private struct UsedChecker: AccountActivityChecking {
    func coverageLimit(of blockchain: Blockchain) -> String? {
        nil
    }

    func evidence(_ addresses: [String], on blockchain: Blockchain) async throws -> [ActivityEvidence] {
        addresses.map { $0.hasSuffix("#0") || $0.hasSuffix("#2") ? .used : .unused }
    }

    func unavailability(of blockchain: Blockchain) -> String? {
        nil
    }
}

private struct NamedSource: DiscoveryAddressSource {
    func candidates(of series: DiscoverySeries, indices: Range<Int>) async throws -> [DiscoveryCandidate] {
        try indices.map {
            DiscoveryCandidate(
                address: "\(series.id)#\($0)",
                index: $0,
                path: try DerivationPath(string: "m/44'/60'/0'/0/\($0)"),
                publicKey: nil
            )
        }
    }
}

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct AccountDiscoveryModelTests {
    private func makeModel(added: @escaping ([DiscoveredAccount]) -> Void = { _ in }) -> AccountDiscoveryModel {
        AccountDiscoveryModel(
            keyStore: KeyStore(deviceId: nil, kind: .local, name: "Test", transport: nil, vendor: nil),
            series: [ethereum],
            service: AccountDiscoveryService(checker: UsedChecker()),
            makeSource: { NamedSource() },
            add: { accounts in
                added(accounts)
                return AccountInsertion(inserted: [], skipped: [])
            }
        )
    }

    private func waitForReview(_ model: AccountDiscoveryModel) async throws {
        for _ in 0..<200 where model.phase != .review {
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test func aScanSelectsEveryFoundAccount() async throws {
        let model = makeModel()
        model.findAccounts()
        try await waitForReview(model)

        #expect(model.phase == .review)
        #expect(model.found.map(\.path.string) == ["m/44'/60'/0'/0/0", "m/44'/60'/0'/0/2"])
        #expect(model.selection == Set(model.found.map(\.id)))
    }

    @Test func addingSendsOnlyTheSelection() async throws {
        var added: [DiscoveredAccount] = []
        let model = makeModel { added = $0 }
        var finished = false
        model.didFinish = { _ in finished = true }

        model.findAccounts()
        try await waitForReview(model)
        model.selection.remove(try #require(model.found.first).id)
        await model.addSelected()

        #expect(added.map(\.path.string) == ["m/44'/60'/0'/0/2"])
        #expect(finished)
    }

    @Test func skippingAddsNothing() async {
        var added = false
        let model = makeModel { _ in added = true }
        var finishedWith: ReefrWallet.Account?? = .none
        model.didFinish = { finishedWith = .some($0) }

        await model.skip()

        #expect(!added)
        #expect(finishedWith == .some(nil))
    }

    @Test func networksToReviewAreRetryableOrSkipped() throws {
        typealias Row = AccountDiscoveryModel.Row
        let account = try discovered(0)

        func row(_ progress: SeriesProgress, found: [DiscoveredAccount] = []) -> Row {
            Row(coverageLimit: nil, found: found, progress: progress, series: ethereum)
        }

        #expect(row(.failed("Timeout")).canRetry)
        #expect(row(.notFinished).canRetry)
        #expect(row(.completed(partial: true)).canRetry)
        #expect(!row(.completed(partial: true), found: [account]).canRetry)
        #expect(!row(.completed(partial: false)).canRetry)
        #expect(!row(.skipped("No project ID")).canRetry)
        #expect(row(.skipped("No project ID")).needsReview)
        #expect(!row(.completed(partial: false), found: [account]).needsReview)
    }

    @Test func restoreSecretsAreClearedAfterSaving() {
        let restore = RestoreBackupModel()
        restore.passphrase = "secret"
        restore.clearSecrets()

        #expect(restore.passphrase.isEmpty)
        #expect(restore.field.phrase.isEmpty)
    }
}
