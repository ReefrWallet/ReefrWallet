//
//  BlockExplorer.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 08.12.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import Foundation
import WalletKit

/// A website that shows a chain's transactions. Each chain offers its own set; the user's pick is kept per chain.
enum BlockExplorer: String, CaseIterable, Identifiable {
    case aptosExplorer
    case arbiscan
    case basescan
    case blockscout
    case blockstream
    case bscscan
    case cardanoscan
    case cexplorer
    case etherscan
    case hyperEVMScan
    case mantlescan
    case mempool
    case monadscan
    case optimismEtherscan
    case polygonscan
    case snowtrace
    case solanaExplorer
    case solscan
    case suiscan
    case suivision
    case tonscan
    case tonviewer
    case tronscan
    case uniscan

    var id: String { rawValue }

    var name: String {
        switch self {
        case .aptosExplorer: "Aptos Explorer"
        case .arbiscan: "Arbiscan"
        case .basescan: "Basescan"
        case .blockscout: "Blockscout"
        case .blockstream: "Blockstream"
        case .bscscan: "BscScan"
        case .cardanoscan: "Cardanoscan"
        case .cexplorer: "Cexplorer"
        case .etherscan: "Etherscan"
        case .hyperEVMScan: "HyperEVMScan"
        case .mantlescan: "Mantlescan"
        case .mempool: "mempool.space"
        case .monadscan: "Monadscan"
        case .optimismEtherscan: "Optimistic Etherscan"
        case .polygonscan: "Polygonscan"
        case .snowtrace: "Snowtrace"
        case .solanaExplorer: "Solana Explorer"
        case .solscan: "Solscan"
        case .suiscan: "Suiscan"
        case .suivision: "SuiVision"
        case .tonscan: "Tonscan"
        case .tonviewer: "Tonviewer"
        case .tronscan: "Tronscan"
        case .uniscan: "Uniscan"
        }
    }
}

// MARK: - Preference

extension BlockExplorer {
    /// Explorers that have pages for `blockchain`, the default first.
    static func options(for blockchain: Blockchain) -> [BlockExplorer] {
        allCases.filter { $0.transactionURL("0", on: blockchain) != nil }
            .sorted { $0.rank < $1.rank }
    }

    /// The user's pick for `blockchain`, else its default; `nil` if it has no explorer.
    static func preferred(for blockchain: Blockchain, defaults: UserDefaults = .standard) -> BlockExplorer? {
        let options = options(for: blockchain)
        let stored = defaults.string(forKey: defaultsKey(for: blockchain)).flatMap(BlockExplorer.init(rawValue:))
        return stored.flatMap { options.contains($0) ? $0 : nil } ?? options.first
    }

    /// `UserDefaults` key of the pick for `blockchain`.
    static func defaultsKey(for blockchain: Blockchain) -> String {
        "PreferredExplorer.\(blockchain.displayName)"
    }

    /// The preferred explorer's page for transaction `hash` on `blockchain`.
    static func transactionURL(_ hash: String, on blockchain: Blockchain) -> URL? {
        preferred(for: blockchain)?.transactionURL(hash, on: blockchain)
    }
}

// MARK: - URLs

extension BlockExplorer {
    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func transactionURL(_ hash: String, on blockchain: Blockchain) -> URL? {
        switch (self, blockchain) {
        case let (.aptosExplorer, .aptos(network)):
            URL(string: "https://explorer.aptoslabs.com/txn/\(hash)?network=\(network == .mainnet ? "mainnet" : "testnet")")
        case let (.blockstream, .bitcoin(network)):
            bitcoinPath(network).map { URL(string: "https://blockstream.info/\($0)tx/\(hash)") } ?? nil
        case let (.mempool, .bitcoin(network)):
            bitcoinPath(network).map { URL(string: "https://mempool.space/\($0)tx/\(hash)") } ?? nil
        case let (.cardanoscan, .cardano(network)):
            URL(string: "https://\(network == .mainnet ? "" : "preprod.")cardanoscan.io/transaction/\(hash)")
        case let (.cexplorer, .cardano(network)):
            URL(string: "https://\(network == .mainnet ? "" : "preprod.")cexplorer.io/tx/\(hash)")
        case let (.solanaExplorer, .solana(network)):
            URL(string: "https://explorer.solana.com/tx/\(hash)\(solanaCluster(network))")
        case let (.solscan, .solana(network)):
            URL(string: "https://solscan.io/tx/\(hash)\(solanaCluster(network))")
        case let (.suiscan, .sui(network)):
            URL(string: "https://suiscan.xyz/\(network == .mainnet ? "mainnet" : "testnet")/tx/\(hash)")
        case let (.suivision, .sui(network)):
            URL(string: "https://\(network == .mainnet ? "" : "testnet.")suivision.xyz/txblock/\(hash)")
        case let (.tonscan, .ton(network)):
            URL(string: "https://\(network == .mainnet ? "" : "testnet.")tonscan.org/tx/\(hash)")
        case let (.tonviewer, .ton(network)):
            URL(string: "https://\(network == .mainnet ? "" : "testnet.")tonviewer.com/transaction/\(hash)")
        case let (.tronscan, .tron(network)):
            URL(string: "https://\(network == .mainnet ? "" : "nile.")tronscan.org/#/transaction/\(hash)")
        case let (_, .evm(chain)):
            evmHost(chain).flatMap { URL(string: "https://\($0)/tx/\(hash)") }
        default:
            nil
        }
    }

    /// Lower ranks are listed first; the chain's own scanner leads.
    private var rank: Int {
        switch self {
        case .blockscout, .blockstream, .cexplorer, .solanaExplorer, .suivision, .tonscan: 1
        default: 0
        }
    }

    private func bitcoinPath(_ network: BitcoinNetwork) -> String? {
        switch network {
        case .mainnet: ""
        case .regtest: nil
        case .signet: "signet/"
        case .testnet: "testnet/"
        }
    }

    private func solanaCluster(_ network: SolanaNetwork) -> String {
        switch network {
        case .devnet: "?cluster=devnet"
        case .mainnet: ""
        case .testnet: "?cluster=testnet"
        }
    }

    // swiftlint:disable:next cyclomatic_complexity
    private func evmHost(_ chain: EVMBlockchain) -> String? {
        let isMainnet = chain.isMainnet

        switch (self, chain) {
        case (.arbiscan, .arbitrum): return isMainnet ? "arbiscan.io" : "sepolia.arbiscan.io"
        case (.basescan, .base): return isMainnet ? "basescan.org" : "sepolia.basescan.org"
        case (.bscscan, .bsc): return isMainnet ? "bscscan.com" : "testnet.bscscan.com"
        case (.etherscan, .ethereum): return isMainnet ? "etherscan.io" : "sepolia.etherscan.io"
        case (.hyperEVMScan, .hyperEVM): return isMainnet ? "hyperevmscan.io" : "testnet.hyperevmscan.io"
        case (.mantlescan, .mantle): return isMainnet ? "mantlescan.xyz" : "sepolia.mantlescan.xyz"
        case (.monadscan, .monad): return isMainnet ? "monadscan.com" : "testnet.monadscan.com"
        case (.optimismEtherscan, .optimism):
            return isMainnet ? "optimistic.etherscan.io" : "sepolia-optimism.etherscan.io"
        case (.polygonscan, .polygon): return isMainnet ? "polygonscan.com" : "amoy.polygonscan.com"
        case (.snowtrace, .avalanche): return isMainnet ? "snowtrace.io" : "testnet.snowtrace.io"
        case (.uniscan, .unichain): return isMainnet ? "uniscan.xyz" : "sepolia.uniscan.xyz"
        case (.blockscout, _): return blockscoutHost(chain)
        default: return nil
        }
    }

    private func blockscoutHost(_ chain: EVMBlockchain) -> String? {
        switch chain {
        case let .arbitrum(network): network == .mainnet ? "arbitrum.blockscout.com" : "arbitrum-sepolia.blockscout.com"
        case let .base(network): network == .mainnet ? "base.blockscout.com" : "base-sepolia.blockscout.com"
        case let .ethereum(network): network == .mainnet ? "eth.blockscout.com" : "eth-sepolia.blockscout.com"
        case let .optimism(network): network == .mainnet ? "explorer.optimism.io" : "optimism-sepolia.blockscout.com"
        case .polygon(.mainnet): "polygon.blockscout.com"
        case let .unichain(network): network == .mainnet ? "unichain.blockscout.com" : "unichain-sepolia.blockscout.com"
        default: nil
        }
    }
}
