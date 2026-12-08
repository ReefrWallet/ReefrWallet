//
//  TransferExtras.swift
//  Reefr Wallet
//
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

/// The optional Data and Note sections of a Tron transfer, as typed. `nil` hides a section.
struct TransferExtras: Equatable {
    var callDataText: String?
    var noteText: String?
}
