//
//  AccountRefresh.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 04.11.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import Foundation
import os

/// The manual refresh routine behind the sidebar's refresh button and pull-to-refresh.
enum AccountRefresh {
    static func enqueueAllApprovals() async {
        let databaseService = DI.injectOrFail(DatabaseService.self)
        do {
            for account in try await databaseService.fetchAllAccounts() {
                enqueueApprovals(account)
            }
        } catch {
            Logger.accounts.error("Approvals: \(String(describing: error), privacy: .public)")
        }
    }

    static func enqueueApprovals(_ account: Account) {
        switch account.blockchain {
        case .evm:
            DI.injectOrFail(EthereumApprovalService.self).enqueueRefresh(account)
        case .tron:
            DI.injectOrFail(TronApprovalService.self).enqueueRefresh(account)
        default:
            break
        }
    }

    /// Refreshes balances and approvals of `accounts`, queues their NFT scans, then nudges the identity, price and DeFi schedulers.
    /// Returns when everything is done.
    static func run(_ accounts: [Account]) async {
        let balancesService = DI.injectOrFail(BalancesService.self)
        let tokenIdentityScheduler = DI.injectOrFail(TokenIdentityScheduler.self)
        let tokenPriceScheduler = DI.injectOrFail(TokenPriceScheduler.self)

        for account in accounts {
            do {
                Logger.accounts.trace("Refresh: balances start \(account.name, privacy: .public)")
                try await balancesService.updateBalances(account)
                Logger.accounts.trace("Refresh: balances done \(account.name, privacy: .public)")
            } catch {
                Logger.accounts.error("\(account.name, privacy: .public): \(String(describing: error), privacy: .public)")
            }

            do {
                try await updateApprovals(account)
            } catch {
                Logger.accounts.error("\(account.name, privacy: .public) approvals: \(String(describing: error), privacy: .public)")
            }

            DI.injectOrFail(NFTService.self).enqueueRefresh(account)
        }

        // Identities and prices refresh on their own schedule; just skip the current idle wait.
        await DI.injectOrFail(DefiScheduler.self).refreshNow()
        await tokenIdentityScheduler.refreshNow()
        await tokenPriceScheduler.refreshNow()
    }

    private static func updateApprovals(_ account: Account) async throws {
        switch account.blockchain {
        case .evm:
            let service = DI.injectOrFail(EthereumApprovalService.self)
            if service.supports(account) {
                try await service.updateApprovals(account)
            }

        case .tron:
            try await DI.injectOrFail(TronApprovalService.self).updateApprovals(account)
        default:
            break
        }
    }
}
