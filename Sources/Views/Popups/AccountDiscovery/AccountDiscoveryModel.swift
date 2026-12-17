//
//  AccountDiscoveryModel.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 26.11.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import Foundation
import Observation
import WalletKit

/// The last step of restoring or connecting a key: explain the lookup, scan
/// every mainnet for used accounts, then add the ones the user keeps.
/// Skipping at any point keeps the saved key store.
@MainActor @Observable
final class AccountDiscoveryModel {
    enum Phase: Equatable {
        case intro
        case review
        case scanning
    }

    struct Row: Identifiable {
        let coverageLimit: String?
        var found: [DiscoveredAccount] = []
        var progress = SeriesProgress.waiting
        let series: DiscoverySeries

        var id: String { series.id }

        /// Not fully checked and retryable: failed, cut short, or partial with nothing found.
        var canRetry: Bool {
            switch progress {
            case let .completed(partial):
                partial && found.isEmpty
            case .failed, .notFinished:
                true
            case .scanning, .skipped, .waiting:
                false
            }
        }

        /// Waiting or checking, so the user can stop it.
        var canStop: Bool {
            !progress.isFinal
        }

        /// Listed under Networks to Review.
        var needsReview: Bool {
            if case .skipped = progress {
                return true
            }

            return canRetry
        }
    }

    typealias Add = @MainActor ([DiscoveredAccount]) async throws -> AccountInsertion
    typealias MakeSource = @Sendable () async throws -> any DiscoveryAddressSource

    let keyStore: KeyStore

    private(set) var addFailure: String?
    private(set) var isAdding = false
    private(set) var phase = Phase.intro
    private(set) var rows: [Row]
    var selection: Set<DiscoveredAccount.ID> = []

    /// Runs when the flow ends: with the first added account, or `nil` on Skip.
    var didFinish: (Account?) -> Void = { _ in }

    private let add: Add
    private let makeSource: MakeSource
    private let onEnd: @Sendable () async -> Void
    private let service: AccountDiscoveryService
    private let stops = DiscoveryStops()
    private var source: (any DiscoveryAddressSource)?
    private var tasks: [Task<Void, Never>] = []

    init(
        keyStore: KeyStore,
        series: [DiscoverySeries],
        service: AccountDiscoveryService,
        makeSource: @escaping MakeSource,
        add: @escaping Add,
        onEnd: @escaping @Sendable () async -> Void = {}
    ) {
        self.add = add
        self.keyStore = keyStore
        self.makeSource = makeSource
        self.onEnd = onEnd
        self.service = service
        rows = series.map { Row(coverageLimit: service.checker.coverageLimit(of: $0.blockchain), series: $0) }
    }

    /// Every account found so far, in series order.
    var found: [DiscoveredAccount] {
        rows.flatMap(\.found)
    }

    /// Nothing found and nothing worth retrying.
    var isEmptyResult: Bool {
        found.isEmpty && !rows.contains(where: \.canRetry)
    }

    var networksToReview: [Row] {
        rows.filter(\.needsReview)
    }

    var selectedAccounts: [DiscoveredAccount] {
        found.filter { selection.contains($0.id) }
    }

    /// Finishes with the selected accounts, or with none.
    func addSelected() async {
        guard !isAdding else {
            return
        }

        let accounts = selectedAccounts

        guard !accounts.isEmpty else {
            await finish(nil)
            return
        }

        isAdding = true
        addFailure = nil

        do {
            let insertion = try await add(accounts)
            isAdding = false
            await finish(insertion.inserted.first)
        } catch {
            isAdding = false
            addFailure = error.localizedDescription
        }
    }

    /// Stops any scan and drops key material; call when the sheet closes.
    func close() {
        tasks.forEach { $0.cancel() }
        tasks = []
        let onEnd = onEnd
        Task { await onEnd() }
    }

    /// Starts the scan of every series.
    func findAccounts() {
        guard phase == .intro else {
            return
        }

        phase = .scanning
        run(rows.map(\.series), preparingSource: true)
    }

    /// Scans `row`'s series again.
    func retry(_ row: Row) {
        guard let index = rows.firstIndex(where: { $0.id == row.id }) else {
            return
        }

        rows[index].found = []
        rows[index].progress = .waiting
        stops.reset(row.series)
        phase = .scanning
        run([row.series], preparingSource: false)
    }

    /// Ends the flow without adding accounts.
    func skip() async {
        await finish(nil)
    }

    /// Stops checking `row`'s series; it ends as not finished, keeping what it found.
    func stop(_ row: Row) {
        stops.stop(row.series)
    }
}

private extension AccountDiscoveryModel {
    func apply(_ update: SeriesUpdate) {
        guard let index = rows.firstIndex(where: { $0.series == update.series }) else {
            return
        }

        let previous = Set(rows[index].found.map(\.id))

        // A scan cut short reports no accounts; keep what it reported before.
        if !update.found.isEmpty || !update.progress.isFinal {
            rows[index].found = update.found
        }

        rows[index].progress = update.progress
        selection.formUnion(rows[index].found.map(\.id).filter { !previous.contains($0) })
    }

    func finish(_ account: Account?) async {
        close()
        didFinish(account)
    }

    func run(_ series: [DiscoverySeries], preparingSource: Bool) {
        let task = Task { [weak self] in
            guard let self else {
                return
            }

            do {
                let source: any DiscoveryAddressSource

                if let existing = self.source {
                    source = existing
                } else {
                    source = try await makeSource()
                    self.source = source
                }

                for await update in service.discover(series, source: source, stops: stops) {
                    apply(update)
                }
            } catch {
                for item in series {
                    apply(SeriesUpdate(found: [], progress: .failed(error.localizedDescription), series: item))
                }
            }

            if rows.allSatisfy(\.progress.isFinal), !Task.isCancelled {
                phase = .review
            }
        }

        tasks.append(task)
    }
}

// MARK: - Factories

extension AccountDiscoveryModel {
    /// Discovery for a software key store whose secret `session` holds: the
    /// seed and Cardano root are read once, every candidate is derived, and
    /// the session ends before the first network call.
    static func software(keyStore: KeyStore, session: KeyStoreSession) -> AccountDiscoveryModel? {
        let series = DiscoverySeries.all(for: .local)
        let accountService = DI.injectOrFail(AccountService.self)

        let makeSource: MakeSource = {
            let (seed, cardanoRoot) = try await session.run {
                try await (keyStore.localSeed(), keyStore.localCardanoRoot())
            }

            await session.end()

            return try await Task.detached(priority: .userInitiated) {
                try SoftwareDiscoverySource.derive(
                    series,
                    seed: seed,
                    cardanoRoot: cardanoRoot,
                    accountService: accountService
                )
            }.value
        }

        return make(keyStore: keyStore, series: series, makeSource: makeSource) { await session.end() }
    }

    /// Discovery for a Trezor key store, read in batches.
    static func trezor(keyStore: KeyStore) -> AccountDiscoveryModel? {
        guard let deviceId = keyStore.deviceId else {
            return nil
        }

        let source = TrezorDiscoverySource(
            deviceId: deviceId,
            accountService: DI.injectOrFail(AccountService.self),
            hardwareService: DI.injectOrFail(HardwareService.self)
        )

        return make(keyStore: keyStore, series: DiscoverySeries.all(for: .trezor), makeSource: { source }, onEnd: {})
    }

    private static func make(
        keyStore: KeyStore,
        series: [DiscoverySeries],
        makeSource: @escaping MakeSource,
        onEnd: @escaping @Sendable () async -> Void
    ) -> AccountDiscoveryModel? {
        guard let keyStoreId = keyStore.id else {
            return nil
        }

        let accountService = DI.injectOrFail(AccountService.self)
        var checker: any AccountActivityChecking = AccountActivityChecker(keyStoreId: keyStoreId)

        #if DEBUG
        if CommandLine.arguments.contains("--stub-account-discovery") {
            checker = StubActivityChecker()
        }
        #endif

        return AccountDiscoveryModel(
            keyStore: keyStore,
            series: series,
            service: AccountDiscoveryService(checker: checker),
            makeSource: makeSource,
            add: { try await accountService.addDiscoveredAccounts($0, keyStore: keyStore) },
            onEnd: onEnd
        )
    }
}
