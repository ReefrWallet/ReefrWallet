//
//  AccountActivityChecker.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 26.11.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import Foundation
import SwiftData
import WalletKit

/// The per-chain evidence of ADR-079: node checks first, then for EVM and
/// Sui addresses the node calls unused, a one-item page from an indexer.
struct AccountActivityChecker: AccountActivityChecking {
    /// Pages an empty indexer answer with a continuation is followed for.
    static let maxEmptyPages = 3
    /// Solana checks run in this many concurrent chunks: an unused owner
    /// takes three sequential requests, some of which the public RPC
    /// answers only after tens of seconds.
    static let solanaParallelism = 4

    let clientProvider: BlockchainClientProvider
    /// Immutable and only used to issue requests; Moya providers are thread-safe.
    nonisolated(unsafe) let historySources: [any TransactionHistorySource]
    /// Owns the throwaway accounts indexers are asked about.
    let keyStoreId: PersistentIdentifier

    init(
        keyStoreId: PersistentIdentifier,
        clientProvider: BlockchainClientProvider = DI.injectOrFail(BlockchainClientProvider.self),
        historySources: [any TransactionHistorySource] = [
            EtherscanTransactionHistorySource(),
            BlockscoutTransactionHistorySource(),
            SuiArchiveTransactionHistorySource()
        ]
    ) {
        self.clientProvider = clientProvider
        self.historySources = historySources
        self.keyStoreId = keyStoreId
    }

    /// `work` on `items` split into up to `count` chunks run concurrently;
    /// the results in item order.
    static func inChunks<Item: Sendable, Output: Sendable>(
        _ items: [Item],
        count: Int,
        _ work: @escaping @Sendable ([Item]) async throws -> [Output]
    ) async throws -> [Output] {
        let size = max(1, (items.count + count - 1) / max(1, count))
        let chunks = stride(from: 0, to: items.count, by: size).map { Array(items[$0 ..< min($0 + size, items.count)]) }

        return try await withThrowingTaskGroup(of: (Int, [Output]).self) { group in
            for (offset, chunk) in chunks.enumerated() {
                group.addTask { try await (offset, work(chunk)) }
            }

            var results = [[Output]](repeating: [], count: chunks.count)

            for try await (offset, output) in group {
                results[offset] = output
            }

            return results.flatMap(\.self)
        }
    }

    func coverageLimit(of blockchain: Blockchain) -> String? {
        switch blockchain {
        case .aptos:
            String(localized: .accountDiscoveryLimitAptos)
        case .bitcoin:
            String(localized: .accountDiscoveryLimitBitcoin)
        case .cardano:
            String(localized: .accountDiscoveryLimitCardano)
        case .evm:
            historySource(for: blockchain) == nil ? String(localized: .accountDiscoveryLimitEvm) : nil
        case .solana:
            String(localized: .accountDiscoveryLimitSolana)
        case .sui:
            historySource(for: blockchain) == nil ? String(localized: .accountDiscoveryLimitSui) : nil
        case .ton, .tron:
            nil
        }
    }

    func evidence(_ addresses: [String], on blockchain: Blockchain) async throws -> [ActivityEvidence] {
        switch blockchain {
        case let .bitcoin(network):
            let client = try clientProvider.bitcoinClient(
                network: network,
                backend: AccountDiscoveryService.bitcoinBackend
            )

            return try await sequential(addresses, on: blockchain) {
                try await client.hasExternalHistory(BitcoinDescriptor(string: $0, network: network)) ? .used : .unused
            }

        case .cardano:
            guard let client = clientProvider.cardanoClient(blockchain: blockchain) else {
                throw ReefrError.notSupported
            }

            return try await sequential(addresses, on: blockchain) {
                try await client.isUsedAccount(CardanoAccountDescriptor(string: $0)) ? .used : .unused
            }

        case .evm:
            let client = try clientProvider.ethereumClient(blockchain: blockchain)
            let used = try await logged("\(blockchain.displayName) RPC activity of \(addresses.count)") {
                try await client.activity(of: addresses.map { try EthereumAddress(string: $0) })
            }

            return try await withIndexer(addresses, used: used, on: blockchain)
        case .solana:
            let client = SolanaRPCClient(endpoint: blockchain.rpcURL, session: clientProvider.urlSession)
            let owners = try addresses.map { try SolanaAddress(string: $0) }

            return try await Self.inChunks(owners, count: Self.solanaParallelism) { chunk in
                try await logged("Solana activity of \(chunk.map(\.string))") { try await client.activity(of: chunk) }
            }.map { $0 ? .used : .unused }
        case .sui:
            let client = try clientProvider.makeClient(blockchain: blockchain)
            let used = try await sequential(addresses, on: blockchain) {
                try await client.isActiveAccount($0) ? .used : .unused
            }

            return try await withIndexer(addresses, used: used.map { $0 == .used }, on: blockchain)
        case .aptos, .ton, .tron:
            let client = try clientProvider.makeClient(blockchain: blockchain)
            return try await sequential(addresses, on: blockchain) {
                try await client.isActiveAccount($0) ? .used : .unused
            }
        }
    }

    /// Whether the indexer lists any transaction for `address`; an empty
    /// page that still has a continuation is followed a few times, then
    /// counted as ``ActivityEvidence/inconclusive``.
    func indexerEvidence(
        _ address: String,
        on blockchain: Blockchain,
        source: any TransactionHistorySource
    ) async throws -> ActivityEvidence {
        let account = probe(address, on: blockchain)
        var cursor: Data?

        for _ in 0 ..< Self.maxEmptyPages {
            let page = try await source.transactionHistory(
                account: account,
                request: BlockchainTransactionHistoryRequest(cursor: cursor, direction: .descending, limit: 1)
            )

            guard page.transactions.isEmpty else {
                return .used
            }

            guard let next = page.nextCursor, !page.reachedBoundary else {
                return .unused
            }

            cursor = next
        }

        return .inconclusive
    }

    func unavailability(of blockchain: Blockchain) -> String? {
        guard case .cardano = blockchain, clientProvider.cardanoClient(blockchain: blockchain) == nil else {
            return nil
        }

        return String(localized: .accountDiscoveryCardanoNeedsProjectId)
    }
}

private extension AccountActivityChecker {
    func historySource(for blockchain: Blockchain) -> (any TransactionHistorySource)? {
        let probe = probe("", on: blockchain)
        return historySources.first { $0.supports(probe) }
    }

    /// A throwaway account an indexer is asked about.
    func probe(_ address: String, on blockchain: Blockchain) -> Account {
        Account(address: address, blockchain: blockchain, derivationPath: nil, keyStoreId: keyStoreId, name: "")
    }

    func sequential(
        _ addresses: [String],
        on blockchain: Blockchain,
        _ check: (String) async throws -> ActivityEvidence
    ) async throws -> [ActivityEvidence] {
        var result: [ActivityEvidence] = []

        for address in addresses {
            try Task.checkCancellation()
            try await result.append(logged("\(blockchain.displayName) \(address)") { try await check(address) })
        }

        return result
    }

    func withIndexer(
        _ addresses: [String],
        used: [Bool],
        on blockchain: Blockchain
    ) async throws -> [ActivityEvidence] {
        guard let source = historySource(for: blockchain) else {
            return used.map { $0 ? .used : .unused }
        }

        var result: [ActivityEvidence] = []

        for (address, isUsed) in zip(addresses, used) {
            try Task.checkCancellation()

            guard !isUsed else {
                result.append(.used)
                continue
            }

            try await result.append(logged("\(blockchain.displayName) \(address) indexer") {
                try await indexerEvidence(address, on: blockchain, source: source)
            })
        }

        return result
    }
}
