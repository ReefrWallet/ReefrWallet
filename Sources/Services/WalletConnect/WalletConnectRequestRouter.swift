//
//  WalletConnectRequestRouter.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 17.10.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import Foundation
import os
import WalletKit

/// Runs one WalletConnect request through the shared ``DappProvider``
/// pipeline (approval prompt, signing) and shapes the response.
@MainActor
struct WalletConnectRequestRouter {
    let approving: any DappApproving
    let providers: [DappNamespace: any DappProvider]
    let signingService: DappSigningService

    init(
        approving: any DappApproving,
        signingService: DappSigningService,
        providers: [any DappProvider] = [
            AptosDappProvider(),
            EthereumDappProvider(),
            SolanaDappProvider(),
            SuiDappProvider(),
            TronDappProvider()
        ]
    ) {
        self.approving = approving
        self.providers = Dictionary(uniqueKeysWithValues: providers.map { (type(of: $0).namespace, $0) })
        self.signingService = signingService
    }

    /// `account` is the one the user approved for the request's chain;
    /// `session` holds the grant for the dapp's origin.
    func handle(
        method: String,
        params: Data,
        chainId: String,
        account: Account,
        origin: String,
        session: DappSession
    ) async -> Result<Data, WalletConnectRPCError> {
        Logger.walletConnect.trace("WC route: \(method, privacy: .public) chain: \(chainId, privacy: .public) account: \(account.address, privacy: .public) origin: \(origin, privacy: .public)")

        guard
            let namespace = WalletConnectChain.dappNamespace(caip2: chainId),
            namespace.matches(account.blockchain),
            let provider = providers[namespace]
        else {
            Logger.walletConnect.trace("WC route: chain not found for \(chainId, privacy: .public), account blockchain: \(String(describing: account.blockchain), privacy: .public)")
            return .failure(Self.rpcError(.chainNotFound))
        }

        do {
            let requestParams = try JSONValue(data: params)
            let adapted = try WalletConnectMethodAdapter.adaptRequest(
                method: method,
                params: requestParams,
                namespace: namespace,
                account: account
            )

            Logger.walletConnect.trace("WC route: adapted to \(adapted.method, privacy: .public)")

            try await grantPermission(namespace, origin: origin, account: account, session: session)

            let context = DappRequestContext(
                origin: origin,
                session: session,
                approving: approving,
                signingService: signingService
            )

            let result = try await DappRequestScope.run(approving: approving) { () async throws(DappError) in
                try await KeyStoreSession.scoped { () async throws(DappError) in
                    try await provider.handle(method: adapted.method, params: adapted.params, context: context)
                }
            }

            Logger.walletConnect.trace("WC route: provider result \(String(describing: result), privacy: .public)")

            let response = try WalletConnectMethodAdapter.adaptResult(
                method: method,
                result: result,
                namespace: namespace,
                request: requestParams
            )

            return try .success(JSONEncoder().encode(response))
        } catch let error as DappError {
            Logger.walletConnect.trace("WC route: DappError \(String(describing: error), privacy: .public) for \(method, privacy: .public) on \(chainId, privacy: .public), account \(account.address, privacy: .public)")
            return .failure(Self.rpcError(error))
        } catch {
            Logger.walletConnect.trace("WC route: error \(String(describing: error), privacy: .public)")
            return .failure(WalletConnectRPCError(code: -32_603, message: "\(error)"))
        }
    }

    /// The proposal approval is the user's consent to this account.
    private func grantPermission(
        _ namespace: DappNamespace,
        origin: String,
        account: Account,
        session: DappSession
    ) async throws(DappError) {
        await session.replaceActiveAccount(account)
        guard await session.grantPermission(namespace, origin: origin, account: account) else {
            let details = await session.diagnostics(namespace)
            Logger.walletConnect.trace("WC route: grant refused for \(account.address, privacy: .public) at \(origin, privacy: .public); \(details, privacy: .public)")

            throw .unauthorized
        }

        let granted = await session.diagnostics(namespace)
        Logger.walletConnect.trace("WC route: granted; \(granted, privacy: .public)")
    }

    static func rpcError(_ error: DappError) -> WalletConnectRPCError {
        switch error {
        case .cardano: WalletConnectRPCError(code: -32_603, message: error.localizedDescription)
        case .chainNotFound: WalletConnectRPCError(code: 4_902, message: error.localizedDescription)
        case .disconnected: WalletConnectRPCError(code: 4_900, message: error.localizedDescription)
        case .internalError: WalletConnectRPCError(code: -32_603, message: error.localizedDescription)
        case .invalidParams: WalletConnectRPCError(code: -32_602, message: error.localizedDescription)
        case .unauthorized: WalletConnectRPCError(code: 4_100, message: error.localizedDescription)
        case .unsupportedMethod: WalletConnectRPCError(code: 4_200, message: error.localizedDescription)
        case .userRejected: WalletConnectRPCError(code: 4_001, message: error.localizedDescription)
        }
    }
}
