//
//  TransferParameters.swift
//  Reefr Wallet
//
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import Foundation
import WalletKit

/// A fully validated transfer to one recipient. Non-nil ⇒ the from/to/token/amount part
/// of the form is ready to proceed.
struct TransferParameters: Equatable {
    let balance: Balance
    /// Tron only: ABI-encoded data calling the recipient contract.
    var callData: Data?
    let cardanoRecipientLovelace: String?
    let decimalAmount: String
    /// Tron only: the transaction's note.
    var note: String?
    let recipient: String
}
