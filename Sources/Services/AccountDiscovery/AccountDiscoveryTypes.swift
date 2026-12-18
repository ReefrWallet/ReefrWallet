//
//  AccountDiscoveryTypes.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 26.11.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import Foundation
import os
import WalletKit

// MARK: - DiscoverySeries

/// One family of default derivation paths that discovery walks: a
/// blockchain with its curve (Aptos, Sui) or script type (Bitcoin).
struct DiscoverySeries: Hashable, Identifiable {
    let blockchain: Blockchain
    let curve: Curve?
    let scriptType: BitcoinScriptType?

    var id: String {
        [blockchain.displayName, curve.map { "\($0)" }, scriptType.map { "\($0)" }]
            .compactMap(\.self)
            .joined(separator: "/")
    }

    /// Bitcoin and Cardano follow BIP-44: accounts up to the first unused
    /// one. Other chains stop after ``AccountDiscoveryService/gapLimit``
    /// unused addresses.
    var stopsAtFirstUnused: Bool {
        switch blockchain {
        case .bitcoin, .cardano: true
        default: false
        }
    }

    /// Every series on every supported mainnet, for a key store of `kind`.
    /// Trezor has no Aptos, Sui or TON support in the app.
    static func all(for kind: KeyStore.Kind) -> [DiscoverySeries] {
        Blockchain.allMainnets
            .filter { !$0.isCustomEVM }
            .flatMap { blockchain -> [DiscoverySeries] in
                switch blockchain {
                case .aptos, .sui:
                    guard kind == .local else {
                        return []
                    }

                    return [.ed25519, .secp256k1].map {
                        DiscoverySeries(blockchain: blockchain, curve: $0, scriptType: nil)
                    }

                case .bitcoin:
                    return [BitcoinScriptType.p2wpkh, .p2tr].map {
                        DiscoverySeries(blockchain: blockchain, curve: .secp256k1, scriptType: $0)
                    }

                case .cardano, .solana:
                    return [DiscoverySeries(blockchain: blockchain, curve: .ed25519, scriptType: nil)]
                case .evm, .tron:
                    return [DiscoverySeries(blockchain: blockchain, curve: .secp256k1, scriptType: nil)]
                case .ton:
                    guard kind == .local else {
                        return []
                    }

                    return [DiscoverySeries(blockchain: blockchain, curve: .ed25519, scriptType: nil)]
                }
            }
    }
}

// MARK: - DiscoveryCandidate

/// A derived address of a series, before it is checked.
struct DiscoveryCandidate: Equatable {
    /// The account's address as ``Account/address`` stores it (a
    /// descriptor for Bitcoin and Cardano).
    let address: String
    let index: Int
    let path: DerivationPath
    /// The raw public key, kept for TON (``Account/publicKey``).
    let publicKey: Data?
}

// MARK: - DiscoveredAccount

/// A used account discovery found, ready for ``AccountService/addDiscoveredAccounts(_:keyStore:)``.
struct DiscoveredAccount: Equatable, Hashable, Identifiable {
    let address: String
    let bitcoinBackend: BitcoinBackendKind?
    let bitcoinScriptType: BitcoinScriptType?
    let blockchain: Blockchain
    let path: DerivationPath
    let publicKey: Data?
    let signatureScheme: Curve?

    var id: String {
        "\(blockchain.displayName)/\(path.string)"
    }

    init(series: DiscoverySeries, candidate: DiscoveryCandidate) {
        address = candidate.address
        bitcoinBackend = series.scriptType == nil ? nil : AccountDiscoveryService.bitcoinBackend
        bitcoinScriptType = series.scriptType
        blockchain = series.blockchain
        path = candidate.path
        publicKey = candidate.publicKey
        signatureScheme = series.curve
    }
}

// MARK: - ActivityEvidence

/// What a check says about one address.
enum ActivityEvidence: Equatable {
    /// The check couldn't tell: not added, and doesn't count toward the gap.
    case inconclusive
    case unused
    case used
}

// MARK: - SeriesProgress

/// Where a series' scan stands.
enum SeriesProgress: Equatable {
    /// Done; `partial` when some addresses were inconclusive.
    case completed(partial: Bool)
    /// A check failed; what was found before it is kept.
    case failed(String)
    /// The scan hit its time limit first.
    case notFinished
    /// Checking; `checked` addresses so far.
    case scanning(checked: Int)
    /// Not checked, e.g. Cardano without a Blockfrost project ID.
    case skipped(String)
    case waiting

    var isFinal: Bool {
        switch self {
        case .completed, .failed, .notFinished, .skipped: true
        case .scanning, .waiting: false
        }
    }
}

/// A change in one series' scan.
struct SeriesUpdate {
    let found: [DiscoveredAccount]
    let progress: SeriesProgress
    let series: DiscoverySeries
}

// MARK: - Protocols

/// Derives the candidate addresses of a series.
protocol DiscoveryAddressSource: Sendable {
    /// Readies the first window of every series at once, e.g. one device
    /// batch for a hardware key. Optional.
    func prepare(_ series: [DiscoverySeries], count: (DiscoverySeries) -> Int) async throws

    /// The candidates of `series` at `indices`, in order.
    func candidates(of series: DiscoverySeries, indices: Range<Int>) async throws -> [DiscoveryCandidate]
}

extension DiscoveryAddressSource {
    func prepare(_ series: [DiscoverySeries], count: (DiscoverySeries) -> Int) async throws {}
}

/// Tells whether addresses have ever been used.
protocol AccountActivityChecking: Sendable {
    /// Why `blockchain` can't be checked at all (e.g. no API key), or `nil`.
    func unavailability(of blockchain: Blockchain) -> String?

    /// The evidence for each of `addresses` on `blockchain`, in order.
    func evidence(_ addresses: [String], on blockchain: Blockchain) async throws -> [ActivityEvidence]

    /// What the check can't see on `blockchain`, shown with its results, or `nil`.
    func coverageLimit(of blockchain: Blockchain) -> String?
}

// MARK: - Logging

/// Runs `body`, logging `label` with its result or error and duration.
func logged<T>(
    _ label: @autoclosure () -> String,
    isolation: isolated (any Actor)? = #isolation,
    _ body: () async throws -> T
) async throws -> T {
    let clock = ContinuousClock()
    let start = clock.now

    do {
        let result = try await body()
        let name = label()
        Logger.discovery.trace("Discovery: \(name, privacy: .public): \(String(describing: result), privacy: .public) in \(clock.now - start, privacy: .public)")
        return result
    } catch {
        let name = label()
        Logger.discovery.warning("Discovery: \(name, privacy: .public) failed after \(clock.now - start, privacy: .public): \(String(describing: error), privacy: .public)")
        throw error
    }
}
