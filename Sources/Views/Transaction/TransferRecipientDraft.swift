//
//  TransferRecipientDraft.swift
//  Reefr Wallet
//
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import Foundation
import SwiftData

/// One recipient's fields as typed.
struct TransferRecipientDraft: Equatable, Identifiable {
    let id = UUID()
    var balanceId: PersistentIdentifier?
    var cardanoRecipientLovelaceText = ""
    var decimalAmountText = "0"
    var receiverText = ""
}
