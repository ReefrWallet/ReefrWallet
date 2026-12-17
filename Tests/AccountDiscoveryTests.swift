import Foundation
import Synchronization
import Testing
import WalletKit
@testable import ReefrWallet

// MARK: - Fakes

/// Candidates named "<series>#<index>", with EVM-style paths.
private struct FakeSource: DiscoveryAddressSource {
    func candidates(of series: DiscoverySeries, indices: Range<Int>) async throws -> [DiscoveryCandidate] {
        try indices.map {
            try DiscoveryCandidate(
                address: "\(series.id)#\($0)",
                index: $0,
                path: DerivationPath(string: "m/44'/60'/0'/0/\($0)"),
                publicKey: nil
            )
        }
    }
}

/// Used, inconclusive and failing addresses by name; counts checked addresses.
private final class FakeChecker: AccountActivityChecking, @unchecked Sendable {
    var delay: Duration?
    /// Chains `delay` applies to, by name; every chain when `nil`.
    var delayed: Set<String>?
    var failing: Set<String> = []
    var inconclusive: Set<Int> = []
    var unavailable: Set<String> = []
    var used: Set<Int> = []

    private let lock = NSLock()
    private var checkedCount = 0

    var checked: Int {
        lock.withLock { checkedCount }
    }

    func coverageLimit(of blockchain: Blockchain) -> String? {
        nil
    }

    func evidence(_ addresses: [String], on blockchain: Blockchain) async throws -> [ActivityEvidence] {
        if let delay, delayed?.contains(blockchain.displayName) ?? true {
            try await Task.sleep(for: delay)
        }

        guard !failing.contains(blockchain.displayName) else {
            throw ReefrError.internalError
        }

        lock.withLock { checkedCount += addresses.count }

        return addresses.map { address in
            let index = Int(address.split(separator: "#").last ?? "") ?? -1

            if used.contains(index) {
                return .used
            }

            return inconclusive.contains(index) ? .inconclusive : .unused
        }
    }

    func unavailability(of blockchain: Blockchain) -> String? {
        unavailable.contains(blockchain.displayName) ? "unavailable" : nil
    }
}

private let ethereum = DiscoverySeries(blockchain: .evm(.ethereum(.mainnet)), curve: .secp256k1, scriptType: nil)
private let bitcoin = DiscoverySeries(blockchain: .bitcoin(.mainnet), curve: .secp256k1, scriptType: .p2wpkh)
private let solana = DiscoverySeries(blockchain: .solana(.mainnet), curve: .ed25519, scriptType: nil)

private func outcome(
    _ series: DiscoverySeries,
    checker: FakeChecker
) async -> (found: [Int], progress: SeriesProgress?) {
    var last: SeriesUpdate?
    await AccountDiscoveryService(checker: checker).scan(series, source: FakeSource()) { last = $0 }

    return (
        last?.found.compactMap { $0.path.segments.last.map { Int($0.index) } } ?? [],
        last?.progress
    )
}

// MARK: - Engine

@Suite(.timeLimit(.minutes(1)))
struct AccountDiscoveryTests {
    @Test func usedAddressesWithinTheGapAreFound() async {
        let checker = FakeChecker()
        checker.used = [0, 5]

        let result = await outcome(ethereum, checker: checker)

        #expect(result.found == [0, 5])
        #expect(result.progress == .completed(partial: false))
    }

    @Test func aUsedAddressPastTheGapIsMissed() async {
        let checker = FakeChecker()
        checker.used = [0, 26]

        #expect(await outcome(ethereum, checker: checker).found == [0])
    }

    @Test func inconclusiveAddressesDoNotCloseTheGap() async {
        let checker = FakeChecker()
        checker.used = [0, 30]
        checker.inconclusive = Set(1 ... 10)

        let result = await outcome(ethereum, checker: checker)

        #expect(result.found == [0, 30])
        #expect(result.progress == .completed(partial: true))
    }

    @Test func scansStopAtTheIndexCap() async {
        let checker = FakeChecker()
        checker.used = Set(0 ..< 500)

        #expect(await outcome(ethereum, checker: checker).found.count == AccountDiscoveryService.indexCap)
    }

    @Test func bitcoinStopsAtTheFirstUnusedAccount() async {
        let checker = FakeChecker()
        checker.used = [0, 2]

        #expect(await outcome(bitcoin, checker: checker).found == [0])
    }

    @Test func aFailedCheckEndsOnlyItsSeries() async {
        let checker = FakeChecker()
        checker.failing = [solana.blockchain.displayName]
        checker.used = [0]

        var final: [DiscoverySeries: SeriesUpdate] = [:]
        for await update in AccountDiscoveryService(checker: checker).discover([ethereum, solana], source: FakeSource())
            where update.progress.isFinal {
            final[update.series] = update
        }

        #expect(final[ethereum]?.progress == .completed(partial: false))
        #expect(final[ethereum]?.found.count == 1)

        guard case .failed = final[solana]?.progress else {
            Issue.record("Solana should have failed")
            return
        }
    }

    @Test func anUnavailableChainIsSkipped() async {
        let checker = FakeChecker()
        checker.unavailable = [solana.blockchain.displayName]

        #expect(await outcome(solana, checker: checker).progress == .skipped("unavailable"))
        #expect(checker.checked == 0)
    }

    @Test func seriesPastTheDeadlineAreNotFinished() async {
        let checker = FakeChecker()
        checker.delay = .seconds(5)
        var service = AccountDiscoveryService(checker: checker)
        service.deadline = .milliseconds(200)

        var final: [DiscoverySeries: SeriesProgress] = [:]
        for await update in service.discover([ethereum, solana], source: FakeSource()) where update.progress.isFinal {
            final[update.series] = update.progress
        }

        #expect(final[ethereum] == .notFinished)
        #expect(final[solana] == .notFinished)
    }

    @Test func aStoppedSeriesEndsAloneAsNotFinished() async {
        let checker = FakeChecker()
        checker.delay = .seconds(30)
        checker.delayed = [ethereum.blockchain.displayName]
        let stops = DiscoveryStops()
        stops.stop(bitcoin)

        var final: [DiscoverySeries: SeriesProgress] = [:]
        let updates = AccountDiscoveryService(checker: checker)
            .discover([ethereum, solana, bitcoin], source: FakeSource(), stops: stops)

        for await update in updates {
            if update.series == ethereum, update.progress == .scanning(checked: 0) {
                stops.stop(ethereum)
            }

            if update.progress.isFinal {
                final[update.series] = update.progress
            }
        }

        #expect(final[ethereum] == .notFinished)
        #expect(final[bitcoin] == .notFinished)
        #expect(final[solana] == .completed(partial: false))
    }

    @Test func seriesCoverEveryMainnetVariant() {
        let local = DiscoverySeries.all(for: .local)
        let trezor = DiscoverySeries.all(for: .trezor)

        #expect(local.count == 22)
        #expect(trezor.count == 17)
        #expect(!local.contains { $0.blockchain.isCustomEVM || !$0.blockchain.isMainnet })
        #expect(!trezor.contains { [.aptos(.mainnet), .sui(.mainnet), .ton(.mainnet)].contains($0.blockchain) })
        #expect(local.filter { $0.blockchain == .sui(.mainnet) }.map(\.curve) == [.ed25519, .secp256k1])
    }
}

// MARK: - Address sources

/// "abandon … about": standard vectors for EVM and Solana account 0.
@Suite(.timeLimit(.minutes(1)))
struct DiscoveryAddressSourceTests {
    private static let mnemonic = try! Mnemonic.fromPhrase( // swiftlint:disable:this force_try
        "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about"
    )

    private let accountService: AccountService
    private let seed: Seed

    init() throws {
        accountService = try AccountService(databaseService: makeDatabaseService())
        seed = Self.mnemonic.toSeed()
    }

    @Test func softwareCandidatesMatchKnownAddresses() async throws {
        let base = DiscoverySeries(blockchain: .evm(.base(.mainnet)), curve: .secp256k1, scriptType: nil)
        let source = try SoftwareDiscoverySource.derive(
            [ethereum, base, solana],
            seed: seed,
            cardanoRoot: .bip39Entropy(Self.mnemonic.entropy),
            accountService: accountService
        )

        let evm = try await source.candidates(of: ethereum, indices: 0 ..< 2)

        #expect(evm.first?.address == "0x9858EfFD232B4033E47d90003D41EC34EcaEda94")
        #expect(evm.first?.path.string == "m/44'/60'/0'/0/0")
        #expect(try await source.candidates(of: base, indices: 0 ..< 2) == evm)
        #expect(try await source.candidates(of: solana, indices: 0 ..< 1).first?.address
            == "HAgk14JpMQLgt6rVgv7cBQFJWFto5Dqxi472uT3DKpqk")
        #expect(try await source.candidates(of: ethereum, indices: 98 ..< 120).count == 2)
    }

    @Test func trezorCandidatesMatchSoftwareOnes() async throws {
        let tron = DiscoverySeries(blockchain: .tron(.mainnet), curve: .secp256k1, scriptType: nil)
        let series = [ethereum, bitcoin, solana, tron]
        let reads = Mutex(0)
        let trezor = TrezorDiscoverySource(accountService: accountService) { batch in
            reads.withLock { $0 += 1 }

            return try batch.map(answer)
        }

        let software = try SoftwareDiscoverySource.derive(
            series,
            seed: seed,
            cardanoRoot: .bip39Entropy(Self.mnemonic.entropy),
            accountService: accountService
        )

        try await trezor.prepare(series) { AccountDiscoveryService.window(of: $0) }

        for item in series {
            let window = 0 ..< AccountDiscoveryService.window(of: item)
            #expect(try await trezor.candidates(of: item, indices: window).map(\.address)
                == software.candidates(of: item, indices: window).map(\.address))
        }

        #expect(reads.withLock { $0 } == 1)
    }

    @Test func aDifferentWalletAbortsTheScan() async throws {
        let other = Mnemonic.generate(wordCount: .`12`).toSeed()
        let calls = Mutex(0)
        let trezor = TrezorDiscoverySource(accountService: accountService) { batch in
            let call = calls.withLock { $0 += 1; return $0 }
            return try batch.map { try answer($0, seed: call == 1 ? seed : other) }
        }

        _ = try await trezor.candidates(of: ethereum, indices: 0 ..< 20)

        await #expect(throws: AccountDiscoveryError.differentWallet) {
            _ = try await trezor.candidates(of: solana, indices: 0 ..< 20)
        }
    }

    /// What a device holding `seed` answers.
    private func answer(_ request: HardwareKeyRequest) throws -> HardwareKeyResponse {
        try answer(request, seed: seed)
    }

    private func answer(_ request: HardwareKeyRequest, seed: Seed) throws -> HardwareKeyResponse {
        switch request {
        case .cardanoXpub:
            throw ReefrError.notSupported
        case let .extendedPublicKey(path):
            return try .extendedPublicKey(seed.masterKey(curve: .secp256k1).derive(path).serializedPublic())
        case let .publicKey(path, curve):
            return try .publicKey(seed.masterKey(curve: curve).derive(path).privateKey().publicKey)
        }
    }
}
