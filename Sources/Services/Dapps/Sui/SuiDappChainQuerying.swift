//
//  SuiDappChainQuerying.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 30.09.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import Foundation
import WalletKit

/// The chain lookups `providers/sui.js` maps onto the bundled
/// `@mysten/sui` `Transaction.build({client})`'s `client.core` to resolve a
/// dapp's `Transaction` JSON into BCS, and the execution of what it then signs.
/// ``SuiGRPCClient`` conforms via an empty extension below; tests substitute a fake.
protocol SuiDappChainQuerying: Sendable {
    func executeTransactionWithEffects(
        transactionData: Data,
        signature: Data
    ) async throws(BroadcastError) -> (digest: String, effects: Data)
    func identifier(transaction: Data, signature: Data) throws -> String
    func ownedCoins(of address: SuiAddress, coinType: String) async throws -> [SuiCoinObject]
    func objects(ids: [String]) async throws -> [SuiObjectInfo]
    func moveFunction(package: String, module: String, name: String) async throws -> SuiMoveFunctionSignature
    func referenceGasPrice() async throws -> UInt64
    func gasCostSummary(transactionData: Data) async throws -> SuiGasCostSummary
}

extension SuiGRPCClient: SuiDappChainQuerying {}
