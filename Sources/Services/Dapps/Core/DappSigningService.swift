//
//  DappSigningService.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 25.09.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import os
import WalletKit

/// Signs a ``SignableMessage`` on behalf of a dapp request, reusing
/// ``TransactionService``'s account → ``Signer`` construction rather than
/// re-deriving keys or reconnecting hardware devices itself. Registered
/// in `InjectCore.registerCore`.
///
/// `@unchecked Sendable`: a DI-injected singleton whose only stored
/// property is set once at init, like every other service in `Sources/Services`
/// — none of them are `Sendable`-annotated, but they're all called from
/// concurrent contexts today. Needed here only because ``DappRequestContext``
/// (`Sendable`) stores one.
final class DappSigningService: @unchecked Sendable {
    private let transactionService: TransactionService

    /// Defaults to the global DI container; tests pass their own
    /// isolated `TransactionService` (mirroring that type's own
    /// `init(databaseService:)` override convention).
    init(transactionService: TransactionService? = nil) {
        self.transactionService = transactionService ?? DI.injectOrFail(TransactionService.self)
    }

    /// Signs a Cardano dapp transaction and returns its witness set. `authorize`
    /// re-validates the approved request immediately before the key is touched.
    func signCardanoTransaction(
        _ transaction: Data,
        paths: [CardanoSigningPath],
        account: Account,
        authorize: @Sendable () async throws(DappError) -> Void
    ) async throws(DappError) -> Data {
        try await cardanoSign(account: account, authorize: authorize) { signer in
            try await signer.signDappTransaction(transaction, paths: paths)
        }
    }

    /// Signs a CIP-8 payload with the key at `path`; `authorize` as above.
    func signCardanoData(
        _ payload: Data,
        address: Data,
        path: CardanoSigningPath,
        account: Account,
        authorize: @Sendable () async throws(DappError) -> Void
    ) async throws(DappError) -> CardanoSignedData {
        try await cardanoSign(account: account, authorize: authorize) { signer in
            try await signer.signData(payload, address: address, path: path)
        }
    }

    private func cardanoSign<T>(
        account: Account,
        authorize: @Sendable () async throws(DappError) -> Void,
        _ body: (any CardanoDappSigner) async throws -> T
    ) async throws(DappError) -> T {
        do {
            return try await transactionService.withCardanoDappSigner(
                for: account,
                beforeKeyAccess: { try await authorize() },
                body
            )
        } catch ReefrError.notSupported {
            throw DappError.unauthorized
        } catch let error as DappError {
            throw error
        } catch {
            Logger.dapps.trace("Dapp Cardano signing error: \(String(describing: error), privacy: .public)")
            throw DappError.internalError("\(error)")
        }
    }

    /// Signs `message` with `account`'s key.
    ///
    /// - Throws: ``DappError/unauthorized`` for a watch-only account, or
    ///   ``DappError/internalError(_:)`` if `account`'s signer doesn't
    ///   support message signing (no chain but Ethereum does yet) or
    ///   signing otherwise fails.
    func signMessage(_ message: SignableMessage, account: Account) async throws(DappError) -> Data {
        Logger.dapps.trace("Dapp signMessage start: \(account.address, privacy: .public)")

        do {
            let signature = try await transactionService.withSigner(for: account) { signer in
                guard let messageSigner = signer as? any MessageSigner else {
                    throw DappError.internalError("this account's signer does not support message signing")
                }

                return try await messageSigner.sign(message: message)
            }

            Logger.dapps.trace("Dapp signMessage done: \(signature.count, privacy: .public) bytes")
            return signature
        } catch ReefrError.notSupported {
            Logger.dapps.trace("Dapp signMessage: not supported")
            throw DappError.unauthorized
        } catch let error as DappError {
            Logger.dapps.trace("Dapp signMessage DappError: \(String(describing: error), privacy: .public)")
            throw error
        } catch {
            Logger.dapps.trace("Dapp signMessage error: \(String(describing: error), privacy: .public)")
            throw DappError.internalError("\(error)")
        }
    }
}
