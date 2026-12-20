//
//  SentTransaction.swift
//  Reefr Wallet
//
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import Foundation
import WalletKit

/// A transaction the network accepted, or may have: its history entry stays until its result is known.
struct SentTransaction: Equatable {
    /// The hash, digest or signature, computed before sending.
    let identifier: String
    var isOutcomeUnknown = false
}

/// Shown when a send ended without a usable reply.
struct TransactionOutcomeUnknownError: LocalizedError {
    var errorDescription: String? {
        String(localized: .transferOutcomeUnknownMessage)
    }
}

extension BroadcastError {
    /// Whether the transaction may have been accepted, so nothing recorded about it may be dropped.
    var isOutcomeUnknown: Bool {
        if case .outcomeUnknown = self {
            return true
        }

        return false
    }
}
