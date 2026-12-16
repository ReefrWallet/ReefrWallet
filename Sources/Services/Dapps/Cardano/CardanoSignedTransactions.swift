//
//  CardanoSignedTransactions.swift
//  Reefr Wallet
//
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import Foundation

/// Body hashes of the transactions signed for dapps since launch.
actor CardanoSignedTransactions {
    private var hashes: Set<Data> = []

    func contains(_ hash: Data) -> Bool {
        hashes.contains(hash)
    }

    func insert(_ hash: Data) {
        hashes.insert(hash)
    }
}
