//
//  SavedAddress.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 22.02.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import SwiftData
import WalletKit

// MARK: - SavedAddress

/// An address book record of one blockchain.
struct SavedAddress: Equatable, Hashable, Identifiable, Sendable {
    let address: String
    let comment: String
    let id: PersistentIdentifier
    let title: String
}

// MARK: - SavedAddressModel

@Model
final class SavedAddressModel {
    var address: String

    @Attribute(originalName: "memo")
    var comment: String

    var title: String = ""

    /// Optional only so stores without the relationship migrate; always set on insert.
    @Relationship(deleteRule: .noAction)
    var blockchain: BlockchainModel?

    init(address: String, blockchain: BlockchainModel, comment: String, title: String) {
        self.address = address
        self.blockchain = blockchain
        self.comment = comment
        self.title = title
    }
}

extension SavedAddress {
    init(model: SavedAddressModel) {
        address = model.address
        comment = model.comment
        id = model.persistentModelID
        title = model.title
    }
}
