import os
import RequestPool
import SwiftData
import SwiftUI
import WalletKit

// MARK: - BalancesService

/// Fetches and persists balances. Per-token refresh requests go through a
/// debounced queue (see ``enqueueBalanceUpdate(account:tokenAddress:blockchain:)``)
/// so bursts of transaction-sync activity collapse into one round of RPC
/// calls instead of one per discovered transfer. ``updateBalances(_:)``
/// bypasses the queue for callers (namely the UI) that want an immediate,
/// full resync of every configured/stored token.
actor BalancesService {
    private static let balanceBatchSize = 20
    /// Long enough that a rate-limited or unreachable endpoint isn't hammered.
    private static let flushRetryDelay = Duration.seconds(30)
    private static let maxFlushRetries = 3

    private lazy var clientProvider = DI.injectOrFail(BlockchainClientProvider.self)
    private let databaseService: DatabaseService
    private let injectedStakingRefresher: (any StakingRefreshing)?

    /// The debounce wait. Cancelled and restarted by every enqueue, but only
    /// while it is still sleeping — see ``startFlush()``.
    private var flushTask: Task<Void, Never>?
    /// The flush currently running, if any. Never cancelled, so its
    /// in-flight requests always complete.
    private var activeFlush: Task<Void, Never>?
    /// Consecutive flushes that put something back on the queue.
    private var flushRetries = 0
    /// The latest Cardano refresh per account; the next one waits for it.
    private var cardanoRefreshes: [PersistentIdentifier: Task<Void, Never>] = [:]
    private var queuedAccountRefreshes: [PersistentIdentifier: Account] = [:]
    private var queuedTokenUpdates: [BalanceUpdateKey: Account] = [:]

    init(databaseService: DatabaseService? = nil, stakingRefresher: (any StakingRefreshing)? = nil) {
        self.databaseService = databaseService ?? DI.injectOrFail(DatabaseService.self)
        injectedStakingRefresher = stakingRefresher
    }

    private var stakingRefresher: any StakingRefreshing {
        injectedStakingRefresher ?? DI.injectOrFail(StakingStateService.self)
    }

    /// Re-reads `account`'s balances and, for staking chains, its staking position.
    /// The two are independent: the position is read even if a balance request fails,
    /// and a failed position read is only logged, so the balance error is the one thrown.
    func updateBalances(_ account: Account, includeStaking: Bool = true) async throws {
        try await RequestChannel.account(account).run(.balances) {
            try await refreshBalances(account, includeStaking: includeStaking)
        }
    }

    private func refreshBalances(_ account: Account, includeStaking: Bool) async throws {
        var failure: (any Error)?

        do {
            try await updateAllBalances(account)

            if let accountId = account.id {
                try await databaseService.setBalancesUpdated(accountId: accountId, at: .now)
            }
        } catch {
            failure = error
        }

        if includeStaking {
            await refreshStaking(account)
        }

        if let failure {
            throw failure
        }
    }

    /// Throws if any balance couldn't be read, after saving the others.
    private func updateAllBalances(_ account: Account) async throws {
        let client = try clientProvider.makeClient(
            blockchain: account.blockchain,
            rpcURL: account.rpcURLOverride,
            backend: account.bitcoinBackend
        )

        if let cardano = client as? CardanoClient {
            try await updateCardanoBalances(account, client: cardano)
        } else if client.isSupported(.allBalances) {
            var snapshot = try await fetchAllBalances(client: client, account: account)

            if client is TonClient {
                try await reconcileTonSnapshot(client: client, account: account, snapshot: &snapshot)
            }

            try await databaseService.updateBalances(account: account, updates: snapshot.balances)
            try snapshot.requireComplete()
        } else {
            let storedTokens = try await databaseService.fetchTokens(account: account)

            let nativeBalance = try await fetchNativeBalance(
                client: client,
                account: account,
                storedTokens: storedTokens
            )

            try await databaseService.updateBalances(account: account, updates: [nativeBalance])

            let tokenAddresses = uniqueTokenAddresses(
                storedTokens.filter { !$0.isNativeToken }.compactMap(\.address),
                blockchain: account.blockchain
            )

            try await updateTokenBalances(
                client: client,
                account: account,
                tokenAddresses: tokenAddresses
            )
        }
    }

    /// Re-reads `account`'s staking position, if its chain has one. Failures are logged.
    private func refreshStaking(_ account: Account) async {
        guard account.blockchain.supportsStaking else {
            return
        }

        do {
            try await stakingRefresher.refresh(account)
        } catch {
            Logger.balances.error("\(account.name, privacy: .public) staking: \(String(describing: error), privacy: .public)")
        }
    }

    func usdValue(accountId: PersistentIdentifier) async throws -> Decimal {
        try await databaseService.usdValue(accountId: accountId)
    }

    func usdValue(keyStoreId: PersistentIdentifier) async throws -> Decimal {
        try await databaseService.usdValue(keyStoreId: keyStoreId)
    }

    /// Enqueues a balance refresh for a single token (`tokenAddress == nil`
    /// means the chain's native asset) instead of updating it inline.
    ///
    /// The queue only drains once a full second passes without a new call here,
    /// and a repeat request for the same account+token replaces whatever was
    /// already queued for it — so a burst of transaction-sync activity
    /// collapses into one round of RPC calls per account instead of one per
    /// discovered transfer. Accounts whose client can fetch every balance in
    /// a single call skip the per-token queue entirely: any of that
    /// account's already-queued token updates are dropped in favor of one
    /// queued full refresh.
    func enqueueBalanceUpdate(account: Account, tokenAddress: String?, blockchain: Blockchain) async {
        guard let accountId = account.id else {
            return
        }

        let client = try? clientProvider.makeClient(
            blockchain: blockchain,
            rpcURL: account.rpcURLOverride,
            backend: account.bitcoinBackend
        )

        if client?.isSupported(.allBalances) == true {
            queuedTokenUpdates = queuedTokenUpdates.filter { $0.key.accountId != accountId }

            queuedAccountRefreshes[accountId] = account
        } else {
            queuedTokenUpdates[BalanceUpdateKey(accountId: accountId, tokenAddress: tokenAddress)] = account
        }

        scheduleFlush()
    }
}

// MARK: - Update queue

private struct BalanceUpdateKey: Hashable {
    let accountId: PersistentIdentifier
    let tokenAddress: String?
}

private extension BalancesService {
    func scheduleFlush(after delay: Duration = .seconds(1)) {
        flushTask?.cancel()
        flushTask = Task { [weak self] in
            try? await Task.sleep(for: delay)

            guard !Task.isCancelled else {
                return
            }

            await self?.startFlush()
        }
    }

    /// Hands the queue off to a flush that a later ``scheduleFlush()`` can't
    /// cancel. Cancelling a running flush used to abort its requests after the queue had already been
    /// cleared, silently dropping those updates.
    ///
    /// Flushes run one at a time: a new one waits for the previous to finish
    /// and then takes everything queued in the meantime.
    func startFlush() {
        // Superseded by a newer enqueue while hopping onto the actor.
        guard !Task.isCancelled else {
            return
        }

        flushTask = nil

        let previous = activeFlush
        activeFlush = Task { [weak self] in
            await previous?.value
            await self?.flushQueue()
        }
    }

    /// Drains the queue, putting back whatever failed and retrying it. The
    /// queue is taken before any request runs, so dropping a failure here
    /// would leave the balance stale until the next transaction touched that
    /// asset. ``maxFlushRetries`` keeps a dead endpoint from becoming a poll.
    func flushQueue() async {
        let accountRefreshes = queuedAccountRefreshes
        let tokenUpdates = queuedTokenUpdates

        queuedAccountRefreshes.removeAll()
        queuedTokenUpdates.removeAll()

        var failedRefreshes: [PersistentIdentifier: Account] = [:]
        var failedTokenUpdates: [BalanceUpdateKey: Account] = [:]

        for (accountId, account) in accountRefreshes {
            do {
                try await updateBalances(account, includeStaking: false)
            } catch {
                Logger.balances.error("\(account.name, privacy: .public): \(String(describing: error), privacy: .public)")
                failedRefreshes[accountId] = account
            }
        }

        for (_, keys) in Dictionary(grouping: tokenUpdates.keys, by: \.accountId) {
            guard let account = keys.first.flatMap({ tokenUpdates[$0] }) else {
                continue
            }

            do {
                try await RequestChannel.account(account).run(.changedBalances) {
                    try await flushTokenUpdates(account: account, tokenAddresses: keys.map(\.tokenAddress))
                }
            } catch {
                Logger.balances.error("\(account.name, privacy: .public): \(String(describing: error), privacy: .public)")
                keys.forEach { failedTokenUpdates[$0] = account }
            }
        }

        // One staking read per account, whether or not its balance requests succeeded.
        var stakingAccounts = accountRefreshes
        for (key, account) in tokenUpdates {
            stakingAccounts[key.accountId] = account
        }

        for account in stakingAccounts.values {
            await refreshStaking(account)
        }

        guard !failedRefreshes.isEmpty || !failedTokenUpdates.isEmpty else {
            flushRetries = 0
            return
        }

        flushRetries += 1

        guard flushRetries <= Self.maxFlushRetries else {
            Logger.balances.error("Giving up on \(failedRefreshes.count + failedTokenUpdates.count, privacy: .public) balance update(s)")
            flushRetries = 0
            return
        }

        // Anything enqueued while this flush ran is newer; it wins.
        queuedAccountRefreshes.merge(failedRefreshes) { current, _ in current }
        queuedTokenUpdates.merge(failedTokenUpdates) { current, _ in current }
        scheduleFlush(after: Self.flushRetryDelay)
    }

    func flushTokenUpdates(account: Account, tokenAddresses: [String?]) async throws {
        let client = try clientProvider.makeClient(
            blockchain: account.blockchain,
            rpcURL: account.rpcURLOverride,
            backend: account.bitcoinBackend
        )

        if tokenAddresses.contains(nil) {
            let storedTokens = try await databaseService.fetchTokens(account: account)

            let nativeBalance = try await fetchNativeBalance(
                client: client,
                account: account,
                storedTokens: storedTokens
            )

            try await databaseService.updateBalances(account: account, updates: [nativeBalance])
        }

        let addresses = uniqueTokenAddresses(tokenAddresses.compactMap(\.self), blockchain: account.blockchain)

        guard !addresses.isEmpty else {
            return
        }

        try await updateTokenBalances(client: client, account: account, tokenAddresses: addresses)
    }
}

// MARK: - Private

private extension BalancesService {
    func fetchAllBalances(
        client: any BlockchainClientProtocol,
        account: Account,
        amounts: [String: BigUInt]? = nil
    ) async throws -> BalanceSnapshot {
        guard client.isSupported(.allBalances) else {
            throw ReefrError.notSupported
        }

        var snapshot = BalanceSnapshot()

        let allAmounts: [String: BigUInt] = if let amounts {
            amounts
        } else {
            try await client.getAllBalances(account.address)
        }

        for (tokenAddress, amount) in allAmounts {
            let tokenInfo: TokenInfo?
            var failure: (any Swift.Error)?

            do {
                tokenInfo = try await client.getTokenInfo(tokenAddress)
            } catch {
                tokenInfo = nil
                failure = error
            }

            let effectiveAddress = tokenInfo?.isNative == true ? nil : tokenAddress
            let storedToken: Token? = if let effectiveAddress {
                try await databaseService.fetchToken(
                    tokenAddress: effectiveAddress,
                    blockchain: account.blockchain
                )
            } else {
                try await databaseService
                    .fetchTokens(blockchain: account.blockchain)
                    .first(where: \.isNativeToken)
            }

            if let token = storedToken {
                try await snapshot.balances.append(makeBalance(account: account, amount: amount, token: token))
            } else {
                // A node can report a coin that this endpoint cannot describe
                // (for example, a package coin from another localnet). Skip
                // that asset so a valid native balance still reaches the UI.
                guard let tokenInfo else {
                    if let failure, failure.isTransient {
                        snapshot.failures.append(failure)
                    }

                    Logger.balances.debug("Skipping balance for unsupported token \(tokenAddress, privacy: .public) on \(account.name, privacy: .public)")
                    continue
                }

                let token = Token(address: effectiveAddress, blockchain: account.blockchain, tokenInfo: tokenInfo)
                try await snapshot.balances.append(makeBalance(account: account, amount: amount, token: token))
            }
        }

        return snapshot
    }

    /// A complete snapshot only discovers holdings, and a zero or an absence in it is not proof. For a token held
    /// before (non-zero stored balance) that the snapshot omits or lists as zero, the snapshot's entry is dropped and
    /// the balance read on-chain replaces the stored one, zero included. When the read fails the stored balance stays.
    func reconcileTonSnapshot(
        client: any BlockchainClientProtocol,
        account: Account,
        snapshot: inout BalanceSnapshot
    ) async throws {
        guard let accountId = account.id else {
            throw ReefrError.invalidData
        }

        let listed = Dictionary(
            snapshot.balances.compactMap { balance in
                balance.token.address.flatMap(Self.tonIdentity).map { ($0, balance.amount) }
            },
            uniquingKeysWith: { first, _ in first }
        )

        let stored = try await databaseService.fetchBalances(accountId: accountId)
        let held = stored.compactMap { balance -> (address: String, amount: BigUInt)? in
            balance.token.address.map { ($0, balance.amount) }
        }

        let suspect = Self.unprovenHoldings(held, listed: listed)
        let read = await Self.readOnChain(suspect) {
            try await client.getBalance(account.address, token: $0)
        }

        // An entry whose read failed is dropped as well: the indexer's zero must not overwrite the stored balance.
        let dropped = Set(suspect.compactMap(Self.tonIdentity))
        snapshot.failures += read.errors
        snapshot.balances.removeAll { balance in
            balance.token.address.flatMap(Self.tonIdentity).map(dropped.contains) ?? false
        }

        for balance in stored {
            if let address = balance.token.address, let amount = read.amounts[address] {
                try await snapshot.balances.append(makeBalance(
                    account: account,
                    amount: amount,
                    token: balance.token
                ))
            }
        }
    }

    func fetchNativeBalance(
        client: any BlockchainClientProtocol,
        account: Account,
        storedTokens: [Token]
    ) async throws -> Balance {
        let amount = try await client.getNativeBalance(account.address)

        let token: Token
        if let existing = storedTokens.first(where: { $0.isNativeToken }) {
            token = existing
        } else {
            let tokenInfo = try await client.getTokenInfo(nil)
            token = Token(address: nil, blockchain: account.blockchain, tokenInfo: tokenInfo)
        }

        return try await makeBalance(account: account, amount: amount, token: token)
    }

    func makeBalance(account: Account, amount: BigUInt, token: Token) async throws -> Balance {
        let decimalAmount = Decimal(
            sign: .plus,
            exponent: -Int(token.decimalsCount),
            significand: Decimal(amount)
        )

        return Balance(
            account: account,
            amount: amount,
            token: token,
            usdValue: token.usdPrice.map { $0 * decimalAmount }
        )
    }

    func updateBalance(account: Account, client: any BlockchainClientProtocol, tokenAddress: String) async throws {
        let amount = try await client.getBalance(account.address, token: tokenAddress)

        if var storedBalance: Balance = try await databaseService.fetchBalance(
            account: account,
            tokenAddress: tokenAddress
        ) {
            storedBalance.amount = amount
            try await databaseService.saveBalance(storedBalance)
        } else if let storedToken = try await databaseService.fetchToken(
            tokenAddress: tokenAddress,
            blockchain: account.blockchain
        ) {
            let balance = try await makeBalance(account: account, amount: amount, token: storedToken)
            try await databaseService.saveBalance(balance)
        } else {
            let tokenInfo = try await client.getTokenInfo(tokenAddress)
            let token = Token(address: tokenAddress, blockchain: account.blockchain, tokenInfo: tokenInfo)
            let balance = Balance(
                account: account,
                amount: amount,
                token: token,
                usdValue: nil
            )

            try await databaseService.saveBalance(balance)
        }
    }

    func updateBalances(account: Account, client: any BlockchainClientProtocol, tokenAddresses: [String]) async throws {
        var balances = try await client.getBalances(account.address, tokens: tokenAddresses)
        var errors: [any Swift.Error] = []

        // EVM results are checksummed, whatever the spelling asked for.
        let read = Set(balances.keys.map { $0.lowercased() })

        // A batch leaves out the tokens it couldn't read without saying why, so ask about those again.
        for tokenAddress in tokenAddresses where !read.contains(tokenAddress.lowercased()) {
            do {
                balances[tokenAddress] = try await client.getBalance(account.address, token: tokenAddress)
            } catch let error where error.isSourceUnavailable {
                Logger.balances.trace("\(account.name, privacy: .public): no balance in \(tokenAddress, privacy: .public): \(String(describing: error), privacy: .public)")
            } catch {
                errors.append(error)
                break
            }
        }

        for (tokenAddress, amount) in balances {
            do {
                try await persistBalance(account: account, client: client, tokenAddress: tokenAddress, amount: amount)
            } catch {
                // One undescribable token must not cost the batch its other balances.
                errors.append(error)
            }
        }

        guard errors.isEmpty else {
            throw PartialBalanceUpdateError(errors: errors)
        }
    }

    func persistBalance(
        account: Account,
        client: any BlockchainClientProtocol,
        tokenAddress: String,
        amount: BigUInt
    ) async throws {
        if let storedToken = try await databaseService.fetchToken(
            tokenAddress: tokenAddress,
            blockchain: account.blockchain
        ) {
            if var storedBalance: Balance = try await databaseService.fetchBalance(
                account: account,
                tokenAddress: tokenAddress
            ) {
                storedBalance.amount = amount
                try await databaseService.saveBalance(storedBalance)
            } else if amount > 0 {
                let balance = Balance(account: account, amount: amount, token: storedToken, usdValue: nil)
                try await databaseService.saveBalance(balance)
            }
        } else if amount > 0 {
            let tokenInfo = try await client.getTokenInfo(tokenAddress)
            let token = Token(address: tokenAddress, blockchain: account.blockchain, tokenInfo: tokenInfo)
            let balance = Balance(account: account, amount: amount, token: token, usdValue: nil)
            try await databaseService.saveBalance(balance)
        }
    }

    func updateIndividualBalances(
        client: any BlockchainClientProtocol,
        account: Account,
        tokenAddresses: [String]
    ) async throws {
        Logger.balances.debug("Requesting individual balances for \(account.address, privacy: .public)")

        let errors = await withTaskGroup(of: (any Swift.Error)?.self) { group in
            for tokenAddress in tokenAddresses {
                group.addTask {
                    do {
                        try await self.updateBalance(account: account, client: client, tokenAddress: tokenAddress)
                        return nil
                    } catch {
                        return error
                    }
                }
            }

            return await group.reduce(into: [any Swift.Error]()) { errors, error in
                if let error {
                    errors.append(error)
                }
            }
        }

        guard errors.isEmpty else {
            throw PartialBalanceUpdateError(errors: errors)
        }
    }

    /// Updates every token's balance in batches. A failed batch doesn't stop the
    /// others; failures are rethrown together once every batch has been tried.
    func updateTokenBalances(
        client: any BlockchainClientProtocol,
        account: Account,
        tokenAddresses: [String]
    ) async throws {
        guard client.isSupported(.multipleBalances) else {
            try await updateIndividualBalances(client: client, account: account, tokenAddresses: tokenAddresses)
            return
        }

        Logger.balances.debug("Requesting bulk balances for \(account.address, privacy: .public)")

        let batches = stride(from: 0, to: tokenAddresses.count, by: Self.balanceBatchSize).map {
            Array(tokenAddresses[$0 ..< min($0 + Self.balanceBatchSize, tokenAddresses.count)])
        }

        let errors = await withTaskGroup(of: (any Swift.Error)?.self) { group in
            for batch in batches {
                group.addTask {
                    do {
                        try await self.updateBalances(account: account, client: client, tokenAddresses: batch)
                        return nil
                    } catch {
                        return error
                    }
                }
            }

            return await group.reduce(into: [any Swift.Error]()) { errors, error in
                if let error {
                    errors.append(error)
                }
            }
        }

        guard errors.isEmpty else {
            Logger.balances.error("\(account.name, privacy: .public): \(errors.count, privacy: .public) of \(batches.count, privacy: .public) balance batches failed: \(errors, privacy: .public)")
            throw PartialBalanceUpdateError(errors: errors)
        }
    }

    /// EVM addresses are case-insensitive, and older rows mix lowercase
    /// (indexer/log) and checksummed spellings of the same contract.
    /// Prefers the checksummed spelling, which is what balance results are keyed by.
    func uniqueTokenAddresses(_ addresses: [String], blockchain: Blockchain) -> [String] {
        guard case .evm = blockchain else {
            var seen: Set<String> = []
            return addresses.filter { seen.insert($0).inserted }
        }

        var order: [String] = []
        var preferred: [String: String] = [:]

        for address in addresses {
            let key = address.lowercased()

            if preferred[key] == nil {
                order.append(key)
                preferred[key] = address
            } else if address != key {
                preferred[key] = address
            }
        }

        return order.compactMap { preferred[$0] }
    }
}

// MARK: - Cardano

extension BalancesService {
    /// Cardano: one UTxO read feeds the account balances and the receive-address rows.
    /// Refreshes of one account run one at a time, so an older read can't overwrite a newer one.
    func updateCardanoBalances(_ account: Account, client: CardanoClient) async throws {
        guard let accountId = account.id else {
            throw ReefrError.invalidData
        }

        let previous = cardanoRefreshes[accountId]
        let task = Task<Void, any Error> {
            await previous?.value
            try await self.refreshCardano(account, accountId: accountId, client: client)
        }

        cardanoRefreshes[accountId] = Task { _ = try? await task.value }
        try await task.value
    }

    func refreshCardano(_ account: Account, accountId: PersistentIdentifier, client: CardanoClient) async throws {
        let owner = try CardanoAccountDescriptor(string: account.address)
        let utxos = try await client.utxoSnapshot(owner)
        var snapshot = try await fetchAllBalances(client: client, account: account, amounts: utxos.balances)

        // The snapshot is complete: stored units it no longer holds are now zero.
        for stored in try await databaseService.fetchBalances(accountId: accountId)
            where utxos.balances[stored.token.address ?? "lovelace"] == nil && stored.amount != 0 {
            try await snapshot.balances.append(makeBalance(account: account, amount: 0, token: stored.token))
        }

        try await databaseService.updateBalances(account: account, updates: snapshot.balances)

        do {
            let indices = try await databaseService.fetchReceiveAddresses(accountId: accountId).map(\.index)
            let rows = try await client.receiveAddresses(owner, including: Set(indices), snapshot: utxos)
            try await databaseService.applyReceiveAddresses(accountId: accountId, rows: rows, observedAt: Date())
        } catch {
            Logger.balances.error("\(account.name, privacy: .public) receive addresses: \(String(describing: error), privacy: .public)")
        }

        try snapshot.requireComplete()
    }
} // swiftlint:disable:this file_length
