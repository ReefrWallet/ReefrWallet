//
//  DiscoveryAddressSources.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 26.11.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import Foundation
import os
import WalletKit

// MARK: - SoftwareDiscoverySource

/// Every candidate of a software key, derived before any network call so
/// the seed and Cardano root can be dropped first.
struct SoftwareDiscoverySource: DiscoveryAddressSource {
    let table: [DiscoverySeries: [DiscoveryCandidate]]

    /// Derives each series' candidates up to its cap. EVM chains share one
    /// derivation per path.
    static func derive(
        _ series: [DiscoverySeries],
        seed: Seed,
        cardanoRoot: CardanoRootSecret,
        accountService: AccountService
    ) throws -> SoftwareDiscoverySource {
        var table: [DiscoverySeries: [DiscoveryCandidate]] = [:]
        var shared: [DerivationPath: String] = [:]

        for item in series {
            table[item] = try (0 ..< AccountDiscoveryService.cap(of: item)).map { index in
                let path = try accountService.defaultPath(
                    for: item.blockchain,
                    accountIndex: UInt64(index),
                    curve: item.curve,
                    scriptType: item.scriptType
                )

                let address: String
                var publicKey: Data?

                switch item.blockchain {
                case let .cardano(network):
                    address = try CardanoAccountDescriptor(root: cardanoRoot, network: network, path: path).string
                case .evm:
                    address = try shared[path] ?? accountService.makeLocalAddress(
                        blockchain: item.blockchain,
                        seed: seed,
                        path: path,
                        signatureScheme: item.curve
                    )

                    shared[path] = address
                case .ton:
                    address = try accountService.makeLocalAddress(
                        blockchain: item.blockchain,
                        seed: seed,
                        path: path,
                        signatureScheme: item.curve
                    )

                    publicKey = try seed.masterKey(curve: .ed25519).derive(path).privateKey().publicKey.rawBytes
                default:
                    address = try accountService.makeLocalAddress(
                        blockchain: item.blockchain,
                        seed: seed,
                        path: path,
                        signatureScheme: item.curve,
                        bitcoinScriptType: item.scriptType
                    )
                }

                return DiscoveryCandidate(address: address, index: index, path: path, publicKey: publicKey)
            }
        }

        return SoftwareDiscoverySource(table: table)
    }

    func candidates(of series: DiscoverySeries, indices: Range<Int>) async throws -> [DiscoveryCandidate] {
        let all = table[series] ?? []
        return Array(all[indices.clamped(to: all.indices)])
    }
}

// MARK: - TrezorDiscoverySource

enum AccountDiscoveryError: LocalizedError, Equatable {
    /// The device now opens another wallet (e.g. another passphrase) than
    /// when the scan started.
    case differentWallet

    var errorDescription: String? {
        switch self {
        case .differentWallet: String(localized: .accountDiscoveryDifferentWallet)
        }
    }
}

/// Reads a Trezor's keys in batches, inside hardware sessions that make no
/// network calls. EVM and Tron read one parent xpub and derive addresses
/// locally. Every batch starts with the master public key; a different one
/// than the first batch's aborts the scan.
actor TrezorDiscoverySource: DiscoveryAddressSource {
    /// Reads one batch from the device.
    typealias Read = @Sendable ([HardwareKeyRequest]) async throws -> [HardwareKeyResponse]

    private static let identityRequest = HardwareKeyRequest.publicKey(DerivationPath(segments: []), .secp256k1)

    private let accountService: AccountService
    private let readBatch: Read
    private var identity: Data?
    private var responses: [HardwareKeyRequest: HardwareKeyResponse] = [:]

    /// Reads from the Trezor with `deviceId`, one hardware session per batch.
    init(deviceId: String, accountService: AccountService, hardwareService: HardwareService) {
        self.init(accountService: accountService) { batch in
            try await hardwareService.session(showsWait: true) {
                let device = try await hardwareService.connect(.trezor, deviceId: deviceId)
                return try await device.readKeys(batch)
            }
        }
    }

    init(accountService: AccountService, read: @escaping Read) {
        self.accountService = accountService
        readBatch = read
    }

    func prepare(_ series: [DiscoverySeries], count: (DiscoverySeries) -> Int) async throws {
        let batch = try series.flatMap { item in
            try (0 ..< count(item)).flatMap { try self.requests(for: item, index: $0) }
        }

        try await read(batch)
    }

    func candidates(of series: DiscoverySeries, indices: Range<Int>) async throws -> [DiscoveryCandidate] {
        try await read(indices.flatMap { try requests(for: series, index: $0) })

        return try indices.map { index in
            let candidatePath = try self.path(of: series, index: index)
            let candidateAddress = try self.address(of: series, path: candidatePath)
            return DiscoveryCandidate(address: candidateAddress, index: index, path: candidatePath, publicKey: nil)
        }
    }
}

private extension TrezorDiscoverySource {
    func address(of series: DiscoverySeries, path: DerivationPath) throws -> String {
        switch series.blockchain {
        case let .bitcoin(network):
            guard let scriptType = series.scriptType,
                  let master = responses[Self.identityRequest]?.publicKey,
                  let xpub = responses[.extendedPublicKey(path)]?.xpub else {
                throw ReefrError.invalidData
            }

            return try BitcoinDescriptor(
                xpub: xpub,
                scriptType: scriptType,
                network: network,
                masterFingerprint: BitcoinDescriptor.fingerprint(of: master),
                accountPath: String(path.string.dropFirst(2))
            ).string
        case let .cardano(network):
            guard let xpub = responses[.cardanoXpub(path)]?.xpub else {
                throw ReefrError.invalidData
            }

            return try CardanoAccountDescriptor(xpub: xpub, network: network).string
        case .evm, .tron:
            guard let index = path.segments.last?.index,
                  let xpub = responses[.extendedPublicKey(Self.parent(of: path))]?.xpub else {
                throw ReefrError.invalidData
            }

            let key = try ExtendedKey.fromSerialized(xpub, curve: .secp256k1).deriveChild(index: index, hardened: false)

            if case .tron = series.blockchain {
                return try TronAddress(publicKey: key.publicKey).string
            }

            return try EthereumAddress(publicKey: key.publicKey).string
        case .solana:
            guard let key = responses[.publicKey(path, .ed25519)]?.publicKey else {
                throw ReefrError.invalidData
            }

            return try SolanaAddress(publicKey: key).string
        case .aptos, .sui, .ton:
            throw ReefrError.notSupported
        }
    }

    static func parent(of path: DerivationPath) -> DerivationPath {
        DerivationPath(segments: Array(path.segments.dropLast()))
    }

    func path(of series: DiscoverySeries, index: Int) throws -> DerivationPath {
        try accountService.defaultPath(
            for: series.blockchain,
            accountIndex: UInt64(index),
            curve: series.curve,
            scriptType: series.scriptType
        )
    }

    /// Reads the requests not answered yet as one batch, after the identity key.
    func read(_ requests: [HardwareKeyRequest]) async throws {
        var seen = Set(responses.keys)
        let missing = requests.filter { seen.insert($0).inserted }

        guard !missing.isEmpty else {
            return
        }

        let batch = [Self.identityRequest] + missing
        Logger.discovery.trace("Discovery: reading \(batch.count, privacy: .public) keys from the Trezor")
        let answers = try await readBatch(batch)
        Logger.discovery.trace("Discovery: read \(answers.count, privacy: .public) keys from the Trezor")

        guard let master = answers.first?.publicKey?.rawBytes, answers.count == batch.count else {
            throw ReefrError.invalidData
        }

        if let identity, identity != master {
            throw AccountDiscoveryError.differentWallet
        }

        identity = master

        for (request, answer) in zip(batch, answers) {
            responses[request] = answer
        }
    }

    func requests(for series: DiscoverySeries, index: Int) throws -> [HardwareKeyRequest] {
        let path = try path(of: series, index: index)

        switch series.blockchain {
        case .bitcoin:
            return [.extendedPublicKey(path)]
        case .cardano:
            return [.cardanoXpub(path)]
        case .evm, .tron:
            return [.extendedPublicKey(Self.parent(of: path))]
        case .solana:
            return [.publicKey(path, .ed25519)]
        case .aptos, .sui, .ton:
            throw ReefrError.notSupported
        }
    }
}
