//
//  TransferPayload.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 06.12.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import Foundation
import WalletKit

/// The call data and note of an EVM or Tron transfer.
struct TransferPayload: Equatable {
    /// ABI-encoded data calling the recipient with the native amount as its value.
    var callData: Data?
    /// A Tron transaction's note, charged the network's memo fee.
    var note: String?

    func builderOptions(for blockchain: Blockchain) -> [BlockchainTransactionBuilderOptions] {
        var options: [BlockchainTransactionBuilderOptions] = []

        switch blockchain {
        case .evm:
            if let callData {
                options.append(.ethereumCallData(callData))
            }

        case .tron:
            if let callData {
                options.append(.tronCallData(callData))
            }

            if let note, !note.isEmpty {
                options.append(.tronMemo(Data(note.utf8)))
            }

        default:
            break
        }

        return options
    }
}
