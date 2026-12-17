//
//  DatabaseService+Account.swift
//  ReefrWallet
//
//  Created by Andrey Yurkevich on 18/09/2026.
//

import SwiftData
import WalletKit

extension DatabaseService {
    func accountUSDValues() throws -> [PersistentIdentifier: Decimal] {
        let accountIds = try modelContext.fetchIdentifiers(FetchDescriptor<AccountModel>())
        var values = Dictionary(uniqueKeysWithValues: accountIds.map { ($0, Decimal.zero) })

        var balances = FetchDescriptor<BalanceModel>()
        balances.relationshipKeyPathsForPrefetching = [\.account, \.token]
        for balance in try modelContext.fetch(balances) {
            let token = balance.token
            if !token.isHidden, let price = token.usdPrice {
                values[balance.account.id, default: 0] += balance.decimalAmount * price
            }
        }

        var staking = FetchDescriptor<StakingModel>()
        staking.relationshipKeyPathsForPrefetching = [\.account, \.token]
        for position in try modelContext.fetch(staking) {
            values[position.account.id, default: 0] += position.stakedUSDValue
        }

        var defi = FetchDescriptor<DefiPositionModel>()
        defi.relationshipKeyPathsForPrefetching = [\.account]
        for position in try modelContext.fetch(defi) {
            values[position.account.id, default: 0] += position.usdValue
        }

        return values
    }

    func deleteAccount(id: PersistentIdentifier) throws {
        let predicate = #Predicate<AccountModel> { $0.persistentModelID == id }

        guard let account = try modelContext.fetch(FetchDescriptor(predicate: predicate)).first else {
            throw ReefrError.notFound
        }

        let unusedTokens = try unusedTokens(blockchainId: account.blockchain.persistentModelID, removingAccountId: id)

        do {
            modelContext.delete(account)
            unusedTokens.forEach(modelContext.delete)
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }
    }

    #if DEBUG
    /// Deletes all accounts across every key store, keeping the key stores themselves.
    func deleteAllAccounts() throws {
        try deleteEach(AccountModel.self)
        try deleteEach(TokenSourceStatusModel.self)
        try deleteEach(BlockchainModel.self)
        try modelContext.save()
    }
    #endif

    func fetchAccount(id: PersistentIdentifier) throws -> Account? {
        try modelContext
            .fetch(FetchDescriptor(predicate: #Predicate<AccountModel> { $0.persistentModelID == id }))
            .first
            .map { try Account(model: $0) }
    }

    func fetchAccounts(
        keyStoreId: PersistentIdentifier,
        blockchain: Blockchain? = nil
    ) throws -> [Account] {
        let serializedBlockchain = try blockchain?.asJSONString()
        let predicate: Predicate<AccountModel>

        // `#Predicate` doesn't compile as an `if` expression branch.
        // swiftformat:disable:next conditionalAssignment
        if let serializedBlockchain {
            predicate = #Predicate<AccountModel> {
                $0.keyStore.persistentModelID == keyStoreId && $0.blockchain.serialized == serializedBlockchain
            }
        } else {
            predicate = #Predicate<AccountModel> {
                $0.keyStore.persistentModelID == keyStoreId
            }
        }

        return try modelContext
            .fetch(FetchDescriptor(predicate: predicate))
            .map { try Account(model: $0) }
    }

    func fetchAllAccounts() throws -> [Account] {
        try modelContext.fetch(FetchDescriptor<AccountModel>()).map { try Account(model: $0) }
    }

    /// Inserts `account`.
    ///
    /// - Throws: ``ReefrError/alreadyExists`` when the key store already has
    ///   its derivation path on its blockchain.
    @discardableResult
    func insertAccount(_ account: Account, keyStore: KeyStore) throws -> PersistentIdentifier {
        let insertion = try insertAccounts([account], keyStore: keyStore)

        guard let id = insertion.inserted.first?.id else {
            throw ReefrError.alreadyExists
        }

        return id
    }

    /// Inserts `accounts` with one save: all of them or, on any error, none.
    /// An account whose derivation path the key store already has on its
    /// blockchain (stored or earlier in `accounts`) is skipped, checked
    /// inside the same transaction.
    func insertAccounts(_ accounts: [Account], keyStore: KeyStore) throws -> AccountInsertion {
        guard let keyStoreId = keyStore.id else {
            throw ReefrError.invalidData
        }

        let keyStorePredicate = #Predicate<KeyStoreModel> { $0.persistentModelID == keyStoreId }

        guard let keyStore = try modelContext.fetch(FetchDescriptor(predicate: keyStorePredicate)).first else {
            throw ReefrError.notFound
        }

        var taken = Set(keyStore.accounts.compactMap { model in
            model.derivationPath.map { "\(model.blockchain.serialized)|\($0)" }
        })
        var blockchains: [String: BlockchainModel] = [:]
        var inserted: [(account: Account, model: AccountModel)] = []
        var skipped: [Account] = []

        do {
            for account in accounts {
                let serialized = try account.blockchain.asJSONString()

                if let path = account.derivationPath?.string, !taken.insert("\(serialized)|\(path)").inserted {
                    skipped.append(account)
                    continue
                }

                let blockchain = try blockchains[serialized]
                    ?? (modelContext
                        .fetch(FetchDescriptor(predicate: #Predicate<BlockchainModel> { $0.serialized == serialized }))
                        .first)
                    ?? BlockchainModel(blockchain: account.blockchain)
                blockchains[serialized] = blockchain

                let model = try AccountModel(account: account, blockchain: blockchain, keyStore: keyStore)
                modelContext.insert(model)
                inserted.append((account, model))
            }

            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }

        return AccountInsertion(
            inserted: inserted.map { entry in
                var account = entry.account
                account.id = entry.model.persistentModelID
                return account
            },
            skipped: skipped
        )
    }

    func renameAccount(id: PersistentIdentifier, name: String) throws {
        let predicate = #Predicate<AccountModel> { $0.persistentModelID == id }

        guard let account = try modelContext.fetch(FetchDescriptor(predicate: predicate)).first else {
            throw ReefrError.notFound
        }

        account.name = name
        try modelContext.save()
    }

    /// Sets the account's RPC endpoint; `nil` restores the network default.
    func setRPCURLOverride(id: PersistentIdentifier, url: URL?) throws -> Account {
        let predicate = #Predicate<AccountModel> { $0.persistentModelID == id }

        guard let account = try modelContext.fetch(FetchDescriptor(predicate: predicate)).first else {
            throw ReefrError.notFound
        }

        account.rpcURLOverride = url?.absoluteString
        try modelContext.save()
        return try Account(model: account)
    }

    func usdValue(accountId: PersistentIdentifier) throws -> Decimal {
        let predicate = #Predicate<AccountModel> { $0.persistentModelID == accountId }

        guard let accountModel = try modelContext.fetch(FetchDescriptor(predicate: predicate)).first else {
            throw ReefrError.notFound
        }

        return accountModel.usdValue()
    }
}

/// What ``DatabaseService/insertAccounts(_:keyStore:)`` committed.
struct AccountInsertion {
    /// The committed accounts, with their ids.
    let inserted: [Account]
    /// Accounts left out because their path was taken.
    let skipped: [Account]
}
