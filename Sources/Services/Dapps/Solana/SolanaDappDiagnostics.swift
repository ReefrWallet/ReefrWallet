//
//  SolanaDappDiagnostics.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 07.12.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import Foundation
import os
import WalletKit

/// Debug-only trace of a dapp-signed Solana transaction: how long signing
/// took, then whether it landed, failed (with program logs) or expired.
/// Dapps that broadcast `signTransaction` results themselves (pump.fun)
/// report failures vaguely, e.g. "transaction not found".
enum SolanaDappDiagnostics {
    private static let pollInterval: Duration = .seconds(3)
    /// A blockhash lives ~150 blocks (~60–90s).
    private static let timeout: TimeInterval = 120

    static func trace(signedTransaction: Data, client: SolanaRPCClient, origin: String, signingStarted: Date) {
        #if DEBUG
        guard
            let transaction = try? SolanaWireTransaction(parsing: signedTransaction),
            let signatureBytes = transaction.signatures.first
        else {
            return
        }

        let signature = Base58.encode(signatureBytes)
        let elapsed = Date().timeIntervalSince(signingStarted).formatted(.number.precision(.fractionLength(1)))
        Logger.dapps.debug("Solana dapp tx \(signature, privacy: .public) from \(origin, privacy: .public) signed in \(elapsed, privacy: .public)s")

        Task.detached(priority: .utility) {
            await follow(signature: signature, recentBlockhash: transaction.recentBlockhash, client: client)
        }
        #endif
    }

    /// The `Program log:` lines of the last (failing) top-level instruction.
    private static func failingLogs(_ logs: [String]) -> [String] {
        let start = logs.lastIndex { $0.hasSuffix(" invoke [1]") } ?? logs.startIndex
        return logs[start...].filter { $0.hasPrefix("Program log:") }
    }

    private static func follow(signature: String, recentBlockhash: Data, client: SolanaRPCClient) async {
        let deadline = Date().addingTimeInterval(timeout)

        while Date() < deadline {
            try? await Task.sleep(for: pollInterval)

            do {
                switch try await client.transactionOutcome(signature: signature, recentBlockhash: recentBlockhash) {
                case let .failed(error, logs):
                    Logger.dapps.error("Solana dapp tx \(signature, privacy: .public) failed on-chain: \(String(describing: error), privacy: .public)\n\(failingLogs(logs).joined(separator: "\n"), privacy: .public)")
                    return
                case .notFound(blockhashValid: false):
                    Logger.dapps.error("Solana dapp tx \(signature, privacy: .public) expired: blockhash no longer valid, never landed")
                    return
                case .notFound(blockhashValid: true):
                    continue
                case .succeeded:
                    Logger.dapps.debug("Solana dapp tx \(signature, privacy: .public) confirmed")
                    return
                }
            } catch {
                Logger.dapps.warning("Solana dapp tx \(signature, privacy: .public) status check failed: \(String(describing: error), privacy: .public)")
            }
        }

        Logger.dapps.warning("Solana dapp tx \(signature, privacy: .public) still not found after \(Int(timeout), privacy: .public)s")
    }
}
