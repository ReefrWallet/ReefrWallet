//
//  DatabaseService+Transaction.swift
//  ReefrWallet
//
//  Created by Andrey Yurkevich on 18/09/2026.
//

import os
import SwiftData
import WalletKit

extension DatabaseService {
    #if DEBUG
    /// Deletes all persisted transaction history and sync cursors so the next
    /// synchronization performs a fresh backfill.
    func deleteAllTransactions() throws {
        let accounts = try modelContext.fetch(FetchDescriptor<AccountModel>())

        for account in accounts {
            for transaction in account.transactions {
                for effect in transaction.effects {
                    modelContext.delete(effect)
                }

                modelContext.delete(transaction)
            }

            if let syncState = account.transactionSyncState {
                account.transactionSyncState = nil
                modelContext.delete(syncState)
            }
        }

        try modelContext.save()
    }
    #endif

    /// Saves `identifier` as a transaction being broadcast, unless the account has it already.
    ///
    /// - Returns: whether one was added.
    func insertBroadcastPlaceholder(identifier: String, for account: Account) throws -> Bool {
        let placeholder = BlockchainTransaction(identifier: identifier, status: .broadcast)
        let stableId = try WalletTransaction(account: account, transaction: placeholder).stableId

        guard try fetchTransactionIndex(stableIds: [stableId]).isEmpty else {
            return false
        }

        try saveTransactions([placeholder], for: account)
        return true
    }

    /// Removes the placeholder a broadcast recorded for `identifier`, if it is still one.
    ///
    /// - Returns: whether one was removed; a confirmed or failed row is never touched.
    @discardableResult
    func removeBroadcastPlaceholder(identifier: String, for account: Account) throws -> Bool {
        let removed = try deleteBroadcastPlaceholder(identifier: identifier, for: account)

        if removed {
            try modelContext.save()
        }

        return removed
    }

    /// Like ``removeBroadcastPlaceholder(identifier:for:)``, but leaves saving to the caller so the removal
    /// can share one save with other changes.
    func deleteBroadcastPlaceholder(identifier: String, for account: Account) throws -> Bool {
        let placeholder = BlockchainTransaction(identifier: identifier, status: .broadcast)
        let stableId = try WalletTransaction(account: account, transaction: placeholder).stableId

        guard
            let model = try fetchTransactionIndex(stableIds: [stableId])[stableId],
            model.status == BlockchainTransactionStatus.broadcast.rawValue
        else {
            return false
        }

        for effect in model.effects {
            modelContext.delete(effect)
        }

        modelContext.delete(model)
        return true
    }

    func fetchTransactions(accountId: PersistentIdentifier) throws -> [WalletTransaction] {
        try modelContext.fetch(transactionDescriptor(accountId: accountId)).map(WalletTransaction.init(model:))
    }

    func fetchTransactionPage(
        accountId: PersistentIdentifier,
        offset: Int,
        limit: Int
    ) throws -> AccountPage<WalletTransaction> {
        var descriptor = transactionDescriptor(accountId: accountId)
        descriptor.fetchOffset = offset
        descriptor.fetchLimit = limit + 1
        descriptor.relationshipKeyPathsForPrefetching = [\.effects]
        let models = try modelContext.fetch(descriptor)
        return AccountPage(
            rows: models.prefix(limit).compactMap { try? WalletTransaction(model: $0) },
            hasMore: models.count > limit
        )
    }

    /// The account's transactions still in the broadcast state, whose payload may hold a pending send.
    func fetchBroadcastTransactions(accountId: PersistentIdentifier) throws -> [WalletTransaction] {
        let status = BlockchainTransactionStatus.broadcast.rawValue
        let predicate = #Predicate<WalletTransactionModel> {
            $0.account.persistentModelID == accountId && $0.status == status
        }

        return try modelContext.fetch(FetchDescriptor(predicate: predicate)).map(WalletTransaction.init(model:))
    }

    func transactionCount(accountId: PersistentIdentifier) throws -> Int {
        try modelContext.fetchCount(FetchDescriptor(predicate: transactionPredicate(accountId: accountId)))
    }

    private func transactionDescriptor(accountId: PersistentIdentifier) -> FetchDescriptor<WalletTransactionModel> {
        FetchDescriptor<WalletTransactionModel>(
            predicate: transactionPredicate(accountId: accountId),
            sortBy: [
                SortDescriptor(\WalletTransactionModel.timestamp, order: .reverse),
                SortDescriptor(\WalletTransactionModel.transactionIndex, order: .reverse),
                SortDescriptor(\WalletTransactionModel.stableId)
            ]
        )
    }

    private func transactionPredicate(accountId: PersistentIdentifier) -> Predicate<WalletTransactionModel> {
        #Predicate { $0.account.persistentModelID == accountId }
    }

    /// The highest block height among the account's stored transactions.
    func latestTransactionBlockHeight(accountId: PersistentIdentifier) throws -> UInt64? {
        var descriptor = FetchDescriptor<WalletTransactionModel>(
            predicate: #Predicate { $0.account.persistentModelID == accountId && $0.blockHeight != nil },
            sortBy: [SortDescriptor(\.blockHeight, order: .reverse)]
        )

        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first?.blockHeight
    }

    func transactionSyncState(accountId: PersistentIdentifier) throws -> WalletTransactionSyncState {
        let predicate = #Predicate<AccountModel> { $0.persistentModelID == accountId }

        guard let account = try modelContext.fetch(FetchDescriptor(predicate: predicate)).first else {
            throw ReefrError.notFound
        }

        if let state = account.transactionSyncState {
            return WalletTransactionSyncState(model: state)
        }

        return WalletTransactionSyncState(accountId: accountId)
    }

    func saveTransactions(
        _ transactions: [BlockchainTransaction],
        for account: Account
    ) throws {
        try saveTransactions(transactions, for: account, syncState: nil)
    }

    /// Upserts `transactions` and, when `syncState` is provided, the account's sync cursor —
    /// both in the same write transaction, so a backfill page costs one `save()` instead of two.
    func saveTransactions( // swiftlint:disable:this function_body_length
        _ transactions: [BlockchainTransaction],
        for account: Account,
        syncState: WalletTransactionSyncState?
    ) throws {
        if syncState != nil {
            try Task.checkCancellation()
        }

        guard let accountId = account.id else {
            throw ReefrError.invalidData
        }

        let accountPredicate = #Predicate<AccountModel> { $0.persistentModelID == accountId }

        guard let accountModel = try modelContext.fetch(FetchDescriptor(predicate: accountPredicate)).first else {
            throw ReefrError.notFound
        }

        let accountKey = try accountId.stableKey()
        let chainIdentifier = try account.blockchain.asJSONString()
        let walletTransactions = transactions.map {
            WalletTransaction(
                accountId: accountId,
                accountKey: accountKey,
                chainIdentifier: chainIdentifier,
                transaction: $0
            )
        }

        var transactionIndex = try fetchTransactionIndex(stableIds: Set(walletTransactions.map(\.stableId)))
        var effectIndex = try fetchEffectIndex(
            stableIds: Set(walletTransactions.flatMap(\.effects).map(\.stableId))
        )

        let tokenAddresses = Set(
            walletTransactions
                .flatMap(\.effects)
                .filter { Self.linkableKinds.contains($0.kind) }
                .compactMap(\.assetIdentifier)
        )

        let balanceIndex = try fetchBalanceIndex(
            accountId: accountId,
            tokenAddresses: tokenAddresses,
            blockchain: account.blockchain
        )

        for transaction in walletTransactions {
            let model: WalletTransactionModel
            if let existing = transactionIndex[transaction.stableId], transaction.isEffectsOnly {
                // Only some effects of a transaction this source doesn't list in full: the
                // stored sender, recipient, payload and status are the better record.
                model = existing
            } else if let existing = transactionIndex[transaction.stableId] {
                model = existing
                model.blockHeight = transaction.blockHeight
                model.blockHash = transaction.blockHash
                model.timestamp = transaction.timestamp
                model.transactionIndex = transaction.transactionIndex
                model.sender = transaction.sender
                model.recipient = transaction.recipient
                let kept = Self.preservingDelivery(
                    incoming: (transaction.status, transaction.rawPayload),
                    existing: (model.status, model.rawPayload)
                )

                model.status = kept.status.rawValue
                model.rawPayload = kept.payload
                // Sources differ in richness. Preserve labels when a source omits them.
                model.counterpartyName = transaction.counterpartyName ?? model.counterpartyName
                model.fee = transaction.fee ?? model.fee
                model.method = transaction.method ?? model.method
            } else {
                model = WalletTransactionModel(account: accountModel, transaction: transaction)
                modelContext.insert(model)
            }

            transactionIndex[transaction.stableId] = model
            Self.dropReplacedLocalEffects(of: model, by: transaction.effects, in: modelContext)

            for effect in transaction.effects {
                let effectModel: WalletTransactionEffectModel
                if let existing = effectIndex[effect.stableId] {
                    effectModel = existing
                    effectModel.effectIndex = effect.index
                    effectModel.kind = effect.kind.rawValue
                    effectModel.assetIdentifier = effect.assetIdentifier
                    effectModel.amount = effect.amount
                    effectModel.sender = effect.sender
                    effectModel.recipient = effect.recipient
                    effectModel.rawPayload = effect.rawPayload
                    if effectModel.transaction != model {
                        effectModel.transaction = model
                    }
                } else {
                    effectModel = WalletTransactionEffectModel(transaction: model, effect: effect)
                    modelContext.insert(effectModel)
                }

                effectIndex[effect.stableId] = effectModel

                if Self.linkableKinds.contains(effect.kind),
                   let tokenAddress = effect.assetIdentifier,
                   let balance = balanceIndex[tokenAddress] {
                    effectModel.balance = balance
                }
            }
        }

        if let syncState {
            applySyncState(syncState, to: accountModel)
        }

        try modelContext.save()
    }

    /// Records the ERC-20 transfer backfill's progress without touching the sync cursors, so a
    /// concurrent forward scan's progress is never overwritten. `complete` ends the backfill.
    func saveTokenBackfillProgress(accountId: PersistentIdentifier, cursor: Data?, complete: Bool) throws {
        try Task.checkCancellation()

        let predicate = #Predicate<AccountModel> { $0.persistentModelID == accountId }

        guard let account = try modelContext.fetch(FetchDescriptor(predicate: predicate)).first else {
            throw ReefrError.notFound
        }

        let model: WalletTransactionSyncStateModel
        if let existing = account.transactionSyncState {
            model = existing
        } else {
            let empty = WalletTransactionSyncState(accountId: accountId)
            model = WalletTransactionSyncStateModel(account: account, state: empty)
            account.transactionSyncState = model
            modelContext.insert(model)
        }

        model.tokenBackfillCursor = complete ? nil : cursor
        model.tokenBackfillVersion = complete ? 1 : model.tokenBackfillVersion
        try modelContext.save()
    }

    func saveTransactionSyncState(_ state: WalletTransactionSyncState) throws {
        try Task.checkCancellation()

        let accountId = state.accountId
        let predicate = #Predicate<AccountModel> { $0.persistentModelID == accountId }

        guard let account = try modelContext.fetch(FetchDescriptor(predicate: predicate)).first else {
            throw ReefrError.notFound
        }

        applySyncState(state, to: account)
        try modelContext.save()
    }

    func linkTransactionTokens(for account: Account) throws {
        try Task.checkCancellation()

        guard let accountId = account.id else {
            throw ReefrError.invalidData
        }

        let effects = try modelContext.fetch(tokenTransferEffects(accountId: accountId, onlyUnlinked: true))
        guard !effects.isEmpty else {
            return
        }

        let balanceIndex = try fetchBalanceIndex(
            accountId: accountId,
            tokenAddresses: Set(effects.compactMap(\.assetIdentifier)),
            blockchain: account.blockchain
        )

        // Some chains spell one token several ways: EVM effects may store a
        // lowercase contract address, Sui a short or a 64-digit coin type.
        var canonicalIndex: [String: BalanceModel] = [:]

        for balance in try fetchBalanceModels(accountId: accountId) {
            if let address = balance.token.address {
                canonicalIndex[Self.canonicalTokenAddress(address, blockchain: account.blockchain)] = balance
            }
        }

        for effect in effects {
            guard let tokenAddress = effect.assetIdentifier,
                  let balance = (balanceIndex[tokenAddress]
                      ?? canonicalIndex[Self.canonicalTokenAddress(tokenAddress, blockchain: account.blockchain)])
            else {
                continue
            }

            effect.balance = balance
        }

        if modelContext.hasChanges {
            try modelContext.save()
        }
    }

    func tokenTransferEffects(
        accountId: PersistentIdentifier,
        onlyUnlinked: Bool = false
    ) -> FetchDescriptor<WalletTransactionEffectModel> {
        let tokenTransfer = BlockchainTransactionEffect.Kind.tokenTransfer.rawValue
        let balanceChange = BlockchainTransactionEffect.Kind.balanceChange.rawValue
        return FetchDescriptor(predicate: #Predicate {
            $0.transaction.account.persistentModelID == accountId
                && ($0.kind == tokenTransfer || $0.kind == balanceChange)
                && $0.assetIdentifier != nil
                && (!onlyUnlinked || $0.balance == nil)
        })
    }

    /// Rewrites stable ids from the old `PersistentIdentifier.description` form, which changed
    /// per launch and duplicated rows on every rescan, and drops the duplicates. A no-op once done.
    func normalizeTransactionStableIds() throws {
        var groups: [String: [WalletTransactionModel]] = [:]
        var accountKeys: [PersistentIdentifier: String] = [:]

        for model in try modelContext.fetch(FetchDescriptor<WalletTransactionModel>()) {
            let accountId = model.account.persistentModelID
            let accountKey = try accountKeys[accountId] ?? accountId.stableKey()
            accountKeys[accountId] = accountKey
            let stableId = WalletTransaction.stableId(
                accountKey: accountKey,
                chainIdentifier: model.chainIdentifier,
                identifier: model.identifier
            )

            groups[stableId, default: []].append(model)
        }

        let stale = groups.filter { stableId, models in models.count > 1 || models[0].stableId != stableId }

        guard !stale.isEmpty else {
            return
        }

        // Prefer the row with a block height (confirmed), so a stale "Pending" copy goes.
        var survivors: [String: WalletTransactionModel] = [:]

        for (stableId, models) in stale {
            let sorted = models.sorted { ($0.blockHeight != nil ? 0 : 1) < ($1.blockHeight != nil ? 0 : 1) }
            survivors[stableId] = sorted[0]
            sorted.dropFirst().forEach(modelContext.delete)
        }

        // Deletes first, so renamed rows can't collide with a unique id still being dropped.
        try modelContext.save()

        for (stableId, model) in survivors {
            let previous = model.stableId
            model.stableId = stableId

            for effect in model.effects {
                effect.stableId = Self.reparentedEffectId(effect, from: previous, to: stableId)
            }
        }

        try modelContext.save()
        Logger.database.debug("Normalized \(stale.count, privacy: .public) transaction ids")
    }
}

private extension DatabaseService {
    func applySyncState(_ state: WalletTransactionSyncState, to account: AccountModel) {
        let model: WalletTransactionSyncStateModel
        if let existing = account.transactionSyncState {
            model = existing
        } else {
            model = WalletTransactionSyncStateModel(account: account, state: state)
            account.transactionSyncState = model
            modelContext.insert(model)
        }

        model.initialBackfillHead = state.initialBackfillHead
        model.descendingCursor = state.descendingCursor
        model.ascendingCursor = state.ascendingCursor
        model.currentHead = state.currentHead
        model.backfillComplete = state.backfillComplete
        model.historyBoundary = state.historyBoundary
        model.lastError = state.lastError
    }

    func fetchBalanceIndex(
        accountId: PersistentIdentifier,
        tokenAddresses: Set<String>,
        blockchain: Blockchain
    ) throws -> [String: BalanceModel] {
        guard !tokenAddresses.isEmpty else {
            return [:]
        }

        let serializedBlockchain = try blockchain.asJSONString()
        let predicate = #Predicate<BalanceModel> { balance in
            if let address = balance.token.address {
                balance.account.persistentModelID == accountId
                    && balance.token.blockchain?.serialized == serializedBlockchain
                    && tokenAddresses.contains(address)
            } else {
                false
            }
        }

        let balances = try modelContext.fetch(FetchDescriptor(predicate: predicate))

        return Dictionary(
            balances.compactMap { balance in balance.token.address.map { ($0, balance) } },
            uniquingKeysWith: { first, _ in first }
        )
    }

    func fetchEffectIndex(stableIds: Set<String>) throws -> [String: WalletTransactionEffectModel] {
        guard !stableIds.isEmpty else {
            return [:]
        }

        let predicate = #Predicate<WalletTransactionEffectModel> { stableIds.contains($0.stableId) }

        let models = try modelContext.fetch(FetchDescriptor(predicate: predicate))
        return Dictionary(models.map { ($0.stableId, $0) }, uniquingKeysWith: { first, _ in first })
    }

    func fetchTransactionIndex(stableIds: Set<String>) throws -> [String: WalletTransactionModel] {
        guard !stableIds.isEmpty else {
            return [:]
        }

        let predicate = #Predicate<WalletTransactionModel> { stableIds.contains($0.stableId) }

        let models = try modelContext.fetch(FetchDescriptor(predicate: predicate))
        return Dictionary(models.map { ($0.stableId, $0) }, uniquingKeysWith: { first, _ in first })
    }
}

private extension DatabaseService {
    func fetchBalanceModels(accountId: PersistentIdentifier) throws -> [BalanceModel] {
        try modelContext.fetch(FetchDescriptor<BalanceModel>(
            predicate: #Predicate { $0.account.persistentModelID == accountId }
        ))
    }
} // swiftlint:disable:this file_length
