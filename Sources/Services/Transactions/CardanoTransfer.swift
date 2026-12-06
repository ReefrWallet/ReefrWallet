//
//  CardanoTransfer.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 06.12.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import WalletKit

// MARK: - Fees

extension FeeEstimationService {
    /// The fee of one transaction paying every transfer in `transfers` from `account`.
    func estimateCardanoFees(transfers: [TransferParameters], account: Account) async throws -> Fees {
        let transaction = try await CardanoTransfer.build(transfers, account: account, clientProvider: clientProvider)
        let unsigned = try JSONDecoder().decode(CardanoUnsignedTransaction.self, from: transaction)
        return Fees(nativeFeeReserve: unsigned.fee)
    }
}

// MARK: - Transactions

extension TransactionService {
    /// Builds one unsigned transaction paying every transfer in `transfers` from `account`.
    func makeCardanoTransaction(transfers: [TransferParameters], account: Account) async throws -> Data {
        try await CardanoTransfer.build(transfers, account: account, clientProvider: clientProvider)
    }
}

// MARK: - CardanoTransfer

private enum CardanoTransfer {
    static func build(
        _ transfers: [TransferParameters],
        account: Account,
        clientProvider: BlockchainClientProvider
    ) async throws -> Data {
        guard case let .cardano(network) = account.blockchain,
              let builder = try clientProvider.makeTransactionBuilder(
                  blockchain: account.blockchain,
                  rpcURL: account.rpcURLOverride
              ) as? CardanoTransactionBuilder else {
            throw ReefrError.invalidData
        }

        let outputs = try transfers.map { try output($0, network: network) }
        let sender = try CardanoAccountDescriptor(string: account.address)
        return try await builder.buildTransfer(sender: sender, outputs: outputs)
    }

    static func output(_ transfer: TransferParameters, network: CardanoNetwork) throws -> CardanoTransferOutput {
        let token = transfer.balance.token
        let recipient = try CardanoAddress(string: transfer.recipient, network: network)
        let amount = try token.smallestUnitAmount(from: transfer.decimalAmount)

        guard !token.isNativeToken else {
            return CardanoTransferOutput(amount: amount, recipient: recipient)
        }

        guard let lovelace = transfer.cardanoRecipientLovelace.flatMap(UInt64.init) else {
            throw ReefrError.invalidData
        }

        return CardanoTransferOutput(
            amount: amount,
            recipient: recipient,
            recipientLovelace: lovelace,
            token: token.address
        )
    }
}
