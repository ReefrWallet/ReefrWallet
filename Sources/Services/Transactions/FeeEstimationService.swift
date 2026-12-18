//
//  FeeEstimationService.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 22.09.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import os
import WalletKit

// MARK: - FeeEstimationService

/// `@unchecked Sendable`: a DI-injected singleton, called from concurrent
/// contexts already (like every other service in `Sources/Services`); needed
/// here only because ``EthereumDappProvider`` (`Sendable`) stores one.
final class FeeEstimationService: @unchecked Sendable {
    lazy var clientProvider = DI.injectOrFail(BlockchainClientProvider.self)

    /// Estimates network fees for a transfer of `token` from `account` to
    /// `recipient`, using each chain's own fee API.
    func estimateFees(
        token: Token,
        decimalAmount: String,
        cardanoRecipientLovelace: String? = nil,
        recipient: String,
        payload: TransferPayload = .init(),
        account: Account
    ) async throws -> Fees {
        // A contract call may send nothing.
        let amount = try token.smallestUnitAmount(from: decimalAmount, allowsZero: payload.callData != nil)

        switch account.blockchain {
        case .aptos:
            return try await estimateAptosFees(token: token, amount: amount, recipient: recipient, account: account)

        case .bitcoin:
            return try await estimateBitcoinFees(amount: amount, recipient: recipient, account: account)

        case .cardano:
            return try await estimateCardanoFees(
                token: token,
                amount: amount,
                recipientLovelace: cardanoRecipientLovelace,
                recipient: recipient,
                account: account
            )

        case .evm:
            return try await estimateEthereumFees(
                token: token,
                amount: amount,
                recipient: recipient,
                callData: payload.callData,
                account: account
            )

        case .solana:
            return try await estimateSolanaFees(token: token, amount: amount, recipient: recipient, account: account)

        case .sui:
            return try await estimateSuiFees(token: token, amount: amount, recipient: recipient, account: account)

        case .ton:
            return try await estimateTonFees(token: token, amount: amount, recipient: recipient, account: account)

        case .tron:
            return await estimateTronFees(
                token: token,
                amount: amount,
                recipient: recipient,
                payload: payload,
                account: account
            )
        }
    }

    /// Estimates network fees for an arbitrary Ethereum call — a dapp's
    /// `eth_sendTransaction`.
    ///
    /// - Parameter to: The call destination, or `nil` for contract creation.
    func estimateFees(
        to: EthereumAddress?,
        value: BigUInt,
        data: Data,
        account: Account
    ) async throws -> Fees {
        let estimate = try await estimateCall(to: to, value: value, data: data, gasLimit: nil, account: account)
        return ethereumFees(rates: estimate.rates, gasLimit: estimate.gasLimit)
    }

    /// Gas limit and fee rates for an arbitrary Ethereum call. Skips
    /// `eth_estimateGas` when `gasLimit` is given.
    func estimateCall(
        to: EthereumAddress?,
        value: BigUInt,
        data: Data,
        gasLimit: BigUInt?,
        account: Account
    ) async throws -> (gasLimit: BigUInt, rates: EthereumFeeRates) {
        let client = try clientProvider.ethereumClient(for: account)
        let sender = try EthereumAddress(string: account.address)

        async let rates = client.feeRates()
        let resolvedGasLimit: BigUInt = if let gasLimit {
            gasLimit
        } else {
            try await client.estimateGas(from: sender, to: to, value: value, data: data)
        }

        return try await (resolvedGasLimit, rates)
    }

    /// Ethereum ``Fees`` for `gasLimit` at the given caps; the displayed
    /// base fee comes from `rates`.
    func ethereumFees(
        rates: EthereumFeeRates,
        gasLimit: BigUInt,
        maxFee: BigUInt,
        maxPriorityFee: BigUInt
    ) -> Fees {
        let baseFee = rates.maxFeePerGas > rates.maxPriorityFeePerGas
            ? (rates.maxFeePerGas - rates.maxPriorityFeePerGas) / 2
            : BigUInt(0)

        return Fees(
            ethereumBaseFee: baseFee.description,
            ethereumMaxFee: maxFee.description,
            ethereumMaxPriorityFee: maxPriorityFee.description,
            nativeFeeReserve: (gasLimit * maxFee).description
        )
    }
}

// MARK: - Private helpers

private extension FeeEstimationService {
    /// What a Tron transfer costs after the account's bandwidth and energy, from the transaction
    /// the node builds for it. When that fails (node unreachable, an address the node refuses) only the fee limit is
    /// returned, with the failure as the estimate's warning.
    func estimateTronFees(
        token: Token,
        amount: BigUInt,
        recipient: String,
        payload: TransferPayload,
        account: Account
    ) async -> Fees {
        let feeLimit = token.isNativeToken ? nil : "100000000"
        let startedAt = Date()

        do {
            let client = try clientProvider.tronClient(for: account)
            let unsigned = try await TronTransactionBuilder(client: client).buildTransfer(
                sender: TronAddress(string: account.address),
                recipient: TronAddress(string: recipient),
                amount: amount,
                token: token.isNativeToken ? nil : token.address,
                options: payload.builderOptions(for: account.blockchain)
            )

            let fee = try await client.estimateFee(for: TronRawTransaction(envelope: unsigned))

            if let resources = fee.resources {
                await DI.inject(TronStakingPositionLoader.self)?
                    .record(resources: resources, startedAt: startedAt, account: account)
            }

            return Fees(nativeFeeReserve: String(fee.burnedSun), tronFee: fee, tronFeeLimit: feeLimit)
        } catch {
            Logger.transactions.error("Tron fee estimate failed: \(String(describing: error), privacy: .public)")

            return Fees(
                estimateWarning: String(localized: .transferEstimateFailed(error.localizedDescription)),
                tronFeeLimit: feeLimit
            )
        }
    }

    /// Builds (and so simulates) the transfer, then reads back the gas the
    /// builder chose. The reserve is `max_gas × price`: the balance the node
    /// requires up front, so a max-amount send still passes validation.
    func estimateAptosFees(token: Token, amount: BigUInt, recipient: String, account: Account) async throws -> Fees {
        let client = try clientProvider.aptosClient(for: account)
        let transaction = try await AptosTransactionBuilder(client: client).buildTransfer(
            sender: account.address,
            recipient: recipient,
            amount: amount,
            token: token.isNativeToken ? nil : token.address
        )

        let gas = try AptosRawTransaction.gasParameters(of: transaction)

        return try Fees(
            aptosGasUnitPrice: String(gas.gasUnitPrice),
            aptosMaxGasAmount: String(gas.maxGasAmount),
            nativeFeeReserve: String(AptosRawTransaction.maxFee(of: transaction))
        )
    }

    /// Builds the unsigned PSBT (which runs coin selection at the current
    /// fee rate) and reads back its implied fee.
    func estimateBitcoinFees(amount: BigUInt, recipient: String, account: Account) async throws -> Fees {
        let client = try clientProvider.bitcoinClient(for: account)
        let builder = BitcoinTransactionBuilder(client: client)

        async let feeRate = client.feeRate()

        let psbt = try await builder.buildTransfer(
            sender: account.address,
            recipient: recipient,
            amount: amount,
            token: nil
        )

        return try await Fees(
            bitcoinFeeRate: String(feeRate),
            nativeFeeReserve: String(client.fee(psbt: psbt))
        )
    }

    func estimateCardanoFees(
        token: Token,
        amount: BigUInt,
        recipientLovelace: String?,
        recipient: String,
        account: Account
    ) async throws -> Fees {
        let builder = try clientProvider.makeTransactionBuilder(
            blockchain: account.blockchain,
            rpcURL: account.rpcURLOverride
        )

        var options: [BlockchainTransactionBuilderOptions] = []

        if !token.isNativeToken {
            guard let recipientLovelace, let lovelace = UInt64(recipientLovelace) else {
                throw ReefrError.invalidData
            }

            options.append(.cardanoRecipientLovelace(lovelace))
        }

        let transaction = try await builder.buildTransfer(
            sender: account.address,
            recipient: recipient,
            amount: amount,
            token: token.isNativeToken ? nil : token.address,
            options: options
        )

        let unsigned = try JSONDecoder().decode(CardanoUnsignedTransaction.self, from: transaction)
        return Fees(cardanoRecipientLovelace: recipientLovelace, nativeFeeReserve: unsigned.fee)
    }

    /// Runs `eth_estimateGas` against the actual call: a value transfer for native ETH, with `callData` if any,
    /// or ERC-20 `transfer(address,uint256)`.
    func estimateEthereumFees(
        token: Token,
        amount: BigUInt,
        recipient: String,
        callData: Data?,
        account: Account
    ) async throws -> Fees {
        let recipientAddress = try EthereumAddress(string: recipient)

        guard !token.isNativeToken else {
            return try await estimateFees(
                to: recipientAddress,
                value: amount,
                data: callData ?? Data(),
                account: account
            )
        }

        guard let tokenAddress = token.address else {
            throw ReefrError.invalidData
        }

        let calldata = EthereumABI.encodeCall(
            selector: EthereumABI.selector("transfer(address,uint256)"),
            parameters: [.address(recipientAddress), .uint256(amount)]
        )

        return try await estimateFees(
            to: EthereumAddress(string: tokenAddress),
            value: 0,
            data: calldata,
            account: account
        )
    }

    func ethereumFees(rates: EthereumFeeRates, gasLimit: BigUInt) -> Fees {
        ethereumFees(
            rates: rates,
            gasLimit: gasLimit,
            maxFee: rates.maxFeePerGas,
            maxPriorityFee: rates.maxPriorityFeePerGas
        )
    }

    /// Builds the unsigned envelope (with the default priority fee) and
    /// prices its message.
    func estimateSolanaFees(token: Token, amount: BigUInt, recipient: String, account: Account) async throws -> Fees {
        let client = try clientProvider.solanaClient(for: account)

        let envelope = try await SolanaTransactionBuilder(client: client).buildTransfer(
            sender: account.address,
            recipient: recipient,
            amount: amount,
            token: token.isNativeToken ? nil : token.address
        )

        let estimate = try await client.estimateFee(transaction: envelope)

        return Fees(
            nativeFeeReserve: String(estimate.fee),
            solanaComputeUnitLimit: estimate.computeUnitLimit.map(String.init),
            solanaPriorityFee: String(estimate.computeUnitPrice)
        )
    }

    /// Builds unsigned BCS bytes for the transfer then simulates them to
    /// produce `suiGasBudget` and `suiGasPrice`.
    func estimateSuiFees(token: Token, amount: BigUInt, recipient: String, account: Account) async throws -> Fees {
        let client = try clientProvider.suiClient(for: account)

        async let gasPrice = client.referenceGasPrice()
        let bcs = try await SuiTransactionBuilder(client: client).buildTransfer(
            sender: account.address,
            recipient: recipient,
            amount: amount,
            token: token.isNativeToken ? nil : token.address
        )

        let grossCost = try await String(client.gasCostSummary(transactionData: bcs).grossCost)

        return try await Fees(
            nativeFeeReserve: grossCost,
            suiGasBudget: grossCost,
            suiGasPrice: String(gasPrice)
        )
    }
}

// MARK: - NFTs

extension FeeEstimationService {
    /// Estimates network fees for sending `quantity` of `nft` by building
    /// (and so simulating) the transfer on each chain.
    func estimateNFTFees(
        nft: NFTReference,
        quantity: BigUInt,
        cardanoRecipientLovelace: String? = nil,
        recipient: String,
        account: Account
    ) async throws -> Fees {
        switch account.blockchain {
        case .aptos:
            return try await estimateAptosNFTFees(nft: nft, recipient: recipient, account: account)
        case .cardano:
            return try await estimateCardanoNFTFees(
                nft: nft,
                quantity: quantity,
                recipientLovelace: cardanoRecipientLovelace,
                recipient: recipient,
                account: account
            )

        case .evm:
            let data = try EthereumTransactionBuilder.nftTransferData(
                from: EthereumAddress(string: account.address),
                to: EthereumAddress(string: recipient),
                nft: nft,
                quantity: quantity
            )

            return try await estimateFees(
                to: EthereumTransactionBuilder.nftContract(nft),
                value: 0,
                data: data,
                account: account
            )

        case .solana:
            return try await estimateSolanaNFTFees(nft: nft, recipient: recipient, account: account)
        case .sui:
            return try await estimateSuiNFTFees(nft: nft, recipient: recipient, account: account)
        case .bitcoin, .ton, .tron:
            throw BlockchainTransactionBuilderError.unsupportedNFT(reason: "\(account.blockchain) has no NFTs")
        }
    }
}

private extension FeeEstimationService {
    func estimateAptosNFTFees(nft: NFTReference, recipient: String, account: Account) async throws -> Fees {
        let client = try clientProvider.aptosClient(for: account)
        let transaction = try await AptosTransactionBuilder(client: client).buildNFTTransfer(
            sender: account.address,
            recipient: recipient,
            nft: nft,
            quantity: 1,
            options: []
        )

        let gas = try AptosRawTransaction.gasParameters(of: transaction)

        return try Fees(
            aptosGasUnitPrice: String(gas.gasUnitPrice),
            aptosMaxGasAmount: String(gas.maxGasAmount),
            nativeFeeReserve: String(AptosRawTransaction.maxFee(of: transaction))
        )
    }

    func estimateCardanoNFTFees(
        nft: NFTReference,
        quantity: BigUInt,
        recipientLovelace: String?,
        recipient: String,
        account: Account
    ) async throws -> Fees {
        guard let recipientLovelace, let lovelace = UInt64(recipientLovelace) else {
            throw ReefrError.invalidData
        }

        let builder = try clientProvider.makeTransactionBuilder(
            blockchain: account.blockchain,
            rpcURL: account.rpcURLOverride
        )

        guard let builder = builder as? any NFTTransactionBuilding else {
            throw ReefrError.invalidData
        }

        let transaction = try await builder.buildNFTTransfer(
            sender: account.address,
            recipient: recipient,
            nft: nft,
            quantity: quantity,
            options: [.cardanoRecipientLovelace(lovelace)]
        )

        let unsigned = try JSONDecoder().decode(CardanoUnsignedTransaction.self, from: transaction)
        return Fees(cardanoRecipientLovelace: recipientLovelace, nativeFeeReserve: unsigned.fee)
    }

    func estimateSolanaNFTFees(nft: NFTReference, recipient: String, account: Account) async throws -> Fees {
        let client = try clientProvider.solanaClient(for: account)
        let envelope = try await SolanaTransactionBuilder(client: client).buildNFTTransfer(
            sender: account.address,
            recipient: recipient,
            nft: nft,
            quantity: 1,
            options: []
        )

        let estimate = try await client.estimateFee(transaction: envelope)

        return Fees(
            nativeFeeReserve: String(estimate.fee),
            solanaComputeUnitLimit: estimate.computeUnitLimit.map(String.init),
            solanaPriorityFee: String(estimate.computeUnitPrice)
        )
    }

    func estimateSuiNFTFees(nft: NFTReference, recipient: String, account: Account) async throws -> Fees {
        let client = try clientProvider.suiClient(for: account)

        async let gasPrice = client.referenceGasPrice()
        let bcs = try await SuiTransactionBuilder(client: client).buildNFTTransfer(
            sender: account.address,
            recipient: recipient,
            nft: nft,
            quantity: 1,
            options: []
        )

        let grossCost = try await String(client.gasCostSummary(transactionData: bcs).grossCost)

        return try await Fees(nativeFeeReserve: grossCost, suiGasBudget: grossCost, suiGasPrice: String(gasPrice))
    }
}
