//
//  SettingsAccountEntry.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 08.12.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import SwiftData
import WalletKit

/// An account row on a blockchain's settings page.
struct SettingsAccountEntry: Identifiable {
    let account: Account
    let id: PersistentIdentifier
    let isWatchOnly: Bool
    let keyStoreName: String

    init?(model: AccountModel) {
        guard let account = try? Account(model: model) else {
            return nil
        }

        self.account = account
        id = model.persistentModelID
        isWatchOnly = model.keyStore.isWatchOnly
        keyStoreName = model.keyStore.name
    }

    /// "Key store · Account", as in transfer sheets.
    var title: String {
        "\(keyStoreName) · \(account.name)"
    }
}
