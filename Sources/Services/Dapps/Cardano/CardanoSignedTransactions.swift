//
//  CardanoSignedTransactions.swift
//  Reefr Wallet
//
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import Foundation

/// The transactions signed for dapps since launch, by body hash, with the accounts that signed them.
actor CardanoSignedTransactions {
    private var signers: [Data: [Account]] = [:]

    func insert(_ hash: Data, signer: Account) {
        guard signers[hash]?.contains(where: { $0.id == signer.id }) != true else {
            return
        }

        signers[hash, default: []].append(signer)
    }

    /// The account whose history the transaction belongs to when `account` submits it: itself if it signed, else
    /// another signer on the same network.
    func signer(of hash: Data, submittedBy account: Account) -> Account? {
        let candidates = signers[hash, default: []].filter { $0.blockchain == account.blockchain }
        return candidates.first { $0.id == account.id } ?? candidates.first
    }
}
