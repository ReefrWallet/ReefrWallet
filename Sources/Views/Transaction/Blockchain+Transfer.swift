//
//  Blockchain+Transfer.swift
//  Reefr Wallet
//
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import WalletKit

extension Blockchain {
    /// Whether a transfer can carry call data (Penpot: Screens / Transaction / Ethereum, Tron).
    var supportsTransferCallData: Bool {
        switch self {
        case .evm, .tron:
            true
        default:
            false
        }
    }

    /// Whether a transfer can carry a note (Penpot: Screens / Transaction / Tron).
    var supportsTransferNote: Bool {
        if case .tron = self {
            return true
        }

        return false
    }

    /// Whether one transfer can pay several recipients.
    var supportsMultipleRecipients: Bool {
        if case .cardano = self {
            return true
        }

        return false
    }
}
