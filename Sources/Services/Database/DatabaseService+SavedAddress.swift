//
//  DatabaseService+SavedAddress.swift
//  ReefrWallet
//
//  Created by Andrey Yurkevich on 04/12/2026.
//

import SwiftData
import WalletKit

extension DatabaseService {
    func deleteSavedAddresses(ids: Set<PersistentIdentifier>) throws {
        try modelContext.delete(
            model: SavedAddressModel.self,
            where: #Predicate { ids.contains($0.persistentModelID) }
        )

        try modelContext.save()
    }

    /// Sorted by title, then address.
    func fetchSavedAddresses(blockchain: Blockchain) throws -> [SavedAddress] {
        let serializedBlockchain = try blockchain.asJSONString()

        return try modelContext
            .fetch(FetchDescriptor<SavedAddressModel>(
                predicate: #Predicate { $0.blockchain?.serialized == serializedBlockchain },
                sortBy: [SortDescriptor(\.title), SortDescriptor(\.address)]
            ))
            .map(SavedAddress.init(model:))
    }

    /// Adds a record to `blockchain`'s address book. Throws `alreadyExists` for an address already saved there.
    @discardableResult
    func insertSavedAddress(
        address: String,
        blockchain: Blockchain,
        comment: String,
        title: String
    ) throws -> PersistentIdentifier {
        let serializedBlockchain = try blockchain.asJSONString()

        let blockchainModel = try modelContext
            .fetch(FetchDescriptor<BlockchainModel>(predicate: #Predicate { $0.serialized == serializedBlockchain }))
            .first ?? {
                let model = try BlockchainModel(blockchain: blockchain)
                modelContext.insert(model)
                return model
            }()

        guard !blockchainModel.savedAddresses.contains(where: { blockchain.isSameAddress($0.address, address) }) else {
            throw ReefrError.alreadyExists
        }

        let model = SavedAddressModel(address: address, blockchain: blockchainModel, comment: comment, title: title)
        modelContext.insert(model)
        try modelContext.save()
        return model.persistentModelID
    }
}

extension Blockchain {
    /// Hex addresses compare case-insensitively (EIP-55 checksums); others exactly.
    func isSameAddress(_ lhs: String, _ rhs: String) -> Bool {
        switch self {
        case .aptos, .evm, .sui:
            lhs.caseInsensitiveCompare(rhs) == .orderedSame
        case .bitcoin, .cardano, .solana, .ton, .tron:
            lhs == rhs
        }
    }
}
