//
//  Logger+Categories.swift
//  Reefr Common
//
//  Created by Andrey Yurkevich on 18/12/2026.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import Foundation
import os

/// Unified-log categories of the app's subsystem. Debug builds only: Release logs nothing.
extension Logger {
    static let accounts = category("Accounts")
    static let app = category("App")
    static let approvals = category("Approvals")
    static let balances = category("Balances")
    static let dapps = category("Dapps")
    static let database = category("Database")
    static let defi = category("DeFi")
    static let discovery = category("Discovery")
    static let hardware = category("Hardware")
    static let nfts = category("NFTs")
    static let prices = category("Prices")
    static let staking = category("Staking")
    static let tests = category("Tests")
    static let tokens = category("Tokens")
    static let transactions = category("Transactions")
    static let walletConnect = category("WalletConnect")

    /// Whether `--verbose` was passed: turns on Reown's and WalletKit's hardware logging.
    static let isVerbose = CommandLine.arguments.contains("--verbose")

    private static func category(_ name: String) -> Logger {
        #if DEBUG
        Logger(subsystem: Bundle.main.bundleIdentifier ?? "xyz.reefr.wallet", category: name)
        #else
        Logger(.disabled)
        #endif
    }
}
