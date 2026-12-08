// swiftlint:disable file_length
import Foundation
import WalletKit

/// Per-chain presentation: how effects are signed, how blocks are named and which table columns apply.
protocol TransactionRowPresenter: Sendable {
    var schema: TransactionTableSchema { get }

    func makeRowModel(_ transaction: WalletTransaction, account: Account) -> TransactionRowModel
}

/// Column titles for the iPad/Mac transactions table; a `nil` title hides that column.
struct TransactionTableSchema: Hashable, Sendable {
    let amountTitle: String
    let blockTitle: String?
    let feeTitle: String?
    let fromTitle: String?
    let hashTitle: String
    let methodTitle: String
    let showsDirection: Bool
    let toTitle: String?
}

enum TransactionRowPresenters {
    static func presenter(for blockchain: Blockchain) -> any TransactionRowPresenter {
        switch blockchain {
        case .aptos:
            AptosTransactionRowPresenter()
        case .bitcoin:
            BitcoinTransactionRowPresenter()
        case .cardano:
            CardanoTransactionRowPresenter()
        case .evm:
            EVMTransactionRowPresenter()
        case .solana:
            SolanaTransactionRowPresenter()
        case .sui:
            SuiTransactionRowPresenter()
        case .ton:
            TonTransactionRowPresenter()
        case .tron:
            TronTransactionRowPresenter()
        }
    }
}

/// Aptos effects are the account's own signed net amounts per asset.
struct AptosTransactionRowPresenter: TransactionRowPresenter {
    let schema = TransactionTableSchema(
        amountTitle: String(localized: .commonAmount),
        blockTitle: String(localized: .commonVersion),
        feeTitle: String(localized: .transactionRowGasApt),
        fromTitle: String(localized: .transactionRowSender),
        hashTitle: String(localized: .transactionRowHash),
        methodTitle: String(localized: .commonFunction),
        showsDirection: false,
        toTitle: nil
    )

    func makeRowModel(_ transaction: WalletTransaction, account: Account) -> TransactionRowModel {
        TransactionRowModel(
            transaction: transaction,
            account: account,
            direction: .signedAmounts,
            blockLabel: transaction.blockHeight.map { String(localized: .transactionRowVersionNumber(String($0))) }
                ?? String(localized: .transactionRowPending)
        )
    }
}

/// Bitcoin effects are net UTXO deltas; there's no single sender/recipient to tabulate.
struct BitcoinTransactionRowPresenter: TransactionRowPresenter {
    let schema = TransactionTableSchema(
        amountTitle: String(localized: .transactionRowBalanceChange),
        blockTitle: String(localized: .transactionRowBlock),
        feeTitle: String(localized: .transactionRowFeeBtc),
        fromTitle: nil,
        hashTitle: String(localized: .transactionRowTransactionId),
        methodTitle: String(localized: .commonType),
        showsDirection: false,
        toTitle: nil
    )

    func makeRowModel(_ transaction: WalletTransaction, account: Account) -> TransactionRowModel {
        TransactionRowModel(
            transaction: transaction,
            account: account,
            direction: .ownedAddresses,
            blockLabel: transaction.blockHeight.map { String(localized: .transactionRowBlockNumber(String($0))) }
                ?? String(localized: .transactionRowInMempool)
        )
    }
}

struct CardanoTransactionRowPresenter: TransactionRowPresenter {
    let schema = TransactionTableSchema(
        amountTitle: String(localized: .transactionRowBalanceChange),
        blockTitle: String(localized: .transactionRowBlock),
        feeTitle: String(localized: .transactionRowFeeAda),
        fromTitle: nil,
        hashTitle: String(localized: .transactionRowHash),
        methodTitle: String(localized: .commonType),
        showsDirection: false,
        toTitle: nil
    )

    func makeRowModel(_ transaction: WalletTransaction, account: Account) -> TransactionRowModel {
        TransactionRowModel(
            transaction: transaction,
            account: account,
            direction: .ownedAddresses,
            blockLabel: transaction.blockHeight.map { String(localized: .transactionRowBlockNumber(String($0))) }
                ?? String(localized: .transactionRowPending)
        )
    }
}

/// EVM rows omit block, direction and fee: the amount's sign and From/To already say enough.
struct EVMTransactionRowPresenter: TransactionRowPresenter {
    let schema = TransactionTableSchema(
        amountTitle: String(localized: .commonAmount),
        blockTitle: nil,
        feeTitle: nil,
        fromTitle: String(localized: .commonFrom),
        hashTitle: String(localized: .transactionRowHash),
        methodTitle: String(localized: .transactionRowMethod),
        showsDirection: false,
        toTitle: String(localized: .commonTo)
    )

    func makeRowModel(_ transaction: WalletTransaction, account: Account) -> TransactionRowModel {
        TransactionRowModel(
            transaction: transaction,
            account: account,
            direction: .addresses,
            blockLabel: transaction.blockHeight.map { String(localized: .transactionRowBlockNumber(String($0))) }
                ?? String(localized: .transactionRowPending)
        )
    }
}

/// Solana effects are signed balance deltas; the target program stands in for a recipient.
struct SolanaTransactionRowPresenter: TransactionRowPresenter {
    let schema = TransactionTableSchema(
        amountTitle: String(localized: .commonValue),
        blockTitle: nil,
        feeTitle: nil,
        fromTitle: String(localized: .transactionRowSigner),
        hashTitle: String(localized: .transactionRowSignature),
        methodTitle: String(localized: .commonAction),
        showsDirection: false,
        toTitle: String(localized: .transactionRowProgram)
    )

    func makeRowModel(_ transaction: WalletTransaction, account: Account) -> TransactionRowModel {
        TransactionRowModel(
            transaction: transaction,
            account: account,
            direction: .signedAmounts,
            blockLabel: transaction.blockHeight.map { String(localized: .commonSlotNumber(String($0))) }
                ?? String(localized: .transactionRowPending)
        )
    }
}

/// TON rows are signed per transaction; the block column is the account's logical time.
struct TonTransactionRowPresenter: TransactionRowPresenter {
    let schema = TransactionTableSchema(
        amountTitle: String(localized: .commonAmount),
        blockTitle: String(localized: .transactionRowBlock),
        feeTitle: String(localized: .transactionFeesNetworkFee),
        fromTitle: String(localized: .transactionRowSender),
        hashTitle: String(localized: .transactionRowHash),
        methodTitle: String(localized: .commonType),
        showsDirection: true,
        toTitle: nil
    )

    func makeRowModel(_ transaction: WalletTransaction, account: Account) -> TransactionRowModel {
        TransactionRowModel(
            transaction: transaction,
            account: account,
            direction: .ownedAddresses,
            blockLabel: transaction.blockHeight.map { String(localized: .transactionRowBlockNumber(String($0))) }
                ?? String(localized: .transactionRowPending)
        )
    }
}

struct SuiTransactionRowPresenter: TransactionRowPresenter {
    let schema = TransactionTableSchema(
        amountTitle: String(localized: .commonAmount),
        blockTitle: nil,
        feeTitle: nil,
        fromTitle: nil,
        hashTitle: String(localized: .transactionRowDigest),
        methodTitle: String(localized: .commonType),
        showsDirection: false,
        toTitle: String(localized: .transactionRowActivityWith)
    )

    func makeRowModel(_ transaction: WalletTransaction, account: Account) -> TransactionRowModel {
        TransactionRowModel(
            transaction: transaction,
            account: account,
            direction: .signedAmounts,
            blockLabel: transaction.blockHeight.map { String(localized: .transactionRowCheckpointNumber(String($0))) }
                ?? String(localized: .transactionRowPending)
        )
    }
}

struct TronTransactionRowPresenter: TransactionRowPresenter {
    let schema = TransactionTableSchema(
        amountTitle: String(localized: .commonAmount),
        blockTitle: nil,
        feeTitle: nil,
        fromTitle: String(localized: .commonFrom),
        hashTitle: String(localized: .transactionRowHash),
        methodTitle: String(localized: .commonType),
        showsDirection: false,
        toTitle: String(localized: .commonTo)
    )

    func makeRowModel(_ transaction: WalletTransaction, account: Account) -> TransactionRowModel {
        TransactionRowModel(
            transaction: transaction,
            account: account,
            direction: .addresses,
            blockLabel: transaction.blockHeight.map { String(localized: .transactionRowBlockNumber(String($0))) }
                ?? String(localized: .transactionRowPending)
        )
    }
}

private extension TransactionRowModel {
    enum Direction {
        case addresses
        case ownedAddresses
        case signedAmounts
    }

    init(transaction: WalletTransaction, account: Account, direction: Direction, blockLabel: String) {
        let effects = transaction.effects.map {
            TransactionRowEffect(effect: $0, account: account, direction: direction)
        }

        let primaryEffect = effects.first
        let isTokenTransfer = Self.isTokenTransfer(effects, direction: direction)
        // Token transfer sources name the token as the counterparty; the transfer's own parties matter instead.
        let counterpartyName = isTokenTransfer ? nil : transaction.counterpartyName
        let (sender, recipient) = isTokenTransfer
            ? (primaryEffect?.sender ?? transaction.sender, primaryEffect?.recipient ?? transaction.recipient)
            : Self.parties(transaction: transaction, primaryEffect: primaryEffect, direction: direction)

        let kind = Self.kind(
            effects: effects,
            recipient: recipient,
            sender: sender,
            accountAddress: account.address
        )

        let nativeToken = account.blockchain.nativeToken
        let isOwnRecipient = isOwnAddress(recipient, account.address)
        let otherParty = Self.otherParty(
            effects: effects,
            recipient: recipient,
            sender: sender,
            accountAddress: account.address
        )

        self.init(
            blockHeight: transaction.blockHeight,
            blockLabel: blockLabel,
            effects: effects,
            fee: transaction.fee.flatMap { Decimal(string: $0) }.map { $0.scaled(by: nativeToken.decimals) },
            feeSymbol: nativeToken.symbol,
            fromLabel: Self.label(sender, account: account),
            id: transaction.stableId,
            identifier: transaction.identifier,
            kind: kind,
            method: transaction.method,
            primaryEffect: primaryEffect,
            recipient: recipient,
            sender: sender,
            status: transaction.status,
            subtitle: Self.subtitle(
                kind: kind,
                counterpartyName: counterpartyName,
                otherParty: otherParty,
                identifier: transaction.identifier
            ),
            timestamp: transaction.timestamp,
            toLabel: isOwnRecipient
                ? Self.label(recipient, account: account)
                : counterpartyName ?? Self.label(recipient ?? otherParty, account: account)
        )
    }

    /// One fungible token moved: the transaction's `to` is the token contract, not the recipient.
    static func isTokenTransfer(_ effects: [TransactionRowEffect], direction: Direction) -> Bool {
        guard case .addresses = direction, let first = effects.first else {
            return false
        }

        return effects.allSatisfy {
            $0.kind == BlockchainTransactionEffect.Kind.tokenTransfer.rawValue
                && !$0.isNFT && $0.assetKey == first.assetKey
        }
    }

    static func parties(
        transaction: WalletTransaction,
        primaryEffect: TransactionRowEffect?,
        direction: Direction
    ) -> (sender: String?, recipient: String?) {
        switch direction {
        case .signedAmounts:
            // Sui (and Solana) can spread one transaction's balance changes
            // across several effects with different counterparties — e.g. a
            // transfer leg plus a self-contained gas leg — so the first
            // effect isn't necessarily the real counterparty. Per-effect
            // `to`/`from` stay authoritative; there's no single top-level
            // counterparty to fall back to.
            (transaction.sender, transaction.recipient)
        case .addresses, .ownedAddresses:
            (transaction.sender ?? primaryEffect?.sender, transaction.recipient ?? primaryEffect?.recipient)
        }
    }

    /// Full address for the table to truncate to fit, or the account's name when it's the account itself.
    static func label(_ address: String?, account: Account) -> String? {
        guard let address else {
            return nil
        }

        return isOwnAddress(address, account.address) ? account.name : address
    }

    /// The address on the other side of the transaction, if any.
    static func otherParty(
        effects: [TransactionRowEffect],
        recipient: String?,
        sender: String?,
        accountAddress: String
    ) -> String? {
        let isOther = { (address: String?) in
            address.map { !isOwnAddress($0, accountAddress) } ?? false
        }

        if isOther(sender) {
            return sender
        }

        if isOther(recipient) {
            return recipient
        }

        return effects.lazy.flatMap { [$0.sender, $0.recipient] }.first(where: isOther) ?? nil
    }

    static func subtitle(
        kind: TransactionRowKind,
        counterpartyName: String?,
        otherParty: String?,
        identifier: String
    ) -> String {
        if let counterpartyName {
            return counterpartyName
        }

        guard let otherParty else {
            return identifier
        }

        return kind == .received
            ? String(localized: .transactionRowFromAddress(otherParty))
            : String(localized: .transactionRowToAddress(otherParty))
    }

    static func kind(
        effects: [TransactionRowEffect],
        recipient: String?,
        sender: String?,
        accountAddress: String
    ) -> TransactionRowKind {
        guard !effects.isEmpty else {
            return .contractCall
        }

        if effects.contains(where: { $0.kind == BlockchainTransactionEffect.Kind.tokenApproval.rawValue }) {
            return .approval
        }

        // Sui (and Solana) transactions routinely split a single transfer into
        // several same-asset legs — e.g. the transfer itself plus a gas-payment
        // or coin-merge leg. Only genuinely different assets make this
        // `.multiAsset`; same-asset legs net into one signed amount below.
        guard Set(effects.map(\.assetKey)).count == 1 else {
            return .multiAsset
        }

        // `sender`/`recipient` above fall back to the *first* effect, which
        // for Sui can be a self-contained gas leg rather than the actual
        // transfer — checking every effect here catches a same-asset,
        // multi-effect transaction that genuinely reaches another address,
        // even when that first effect alone looks like a self-transfer.
        let touchesOtherAddress = effects.contains { effect in
            let senderIsOther = effect.sender
                .map { !isOwnAddress($0, accountAddress) } ?? false
            let recipientIsOther = effect.recipient
                .map { !isOwnAddress($0, accountAddress) } ?? false
            return senderIsOther || recipientIsOther
        }

        if !touchesOtherAddress,
           isOwnAddress(sender, accountAddress),
           isOwnAddress(recipient, accountAddress) {
            return .selfTransfer
        }

        guard let netAmount = effects.reduce(Decimal?.some(0), { total, effect in
            guard let total, let amount = effect.amount else {
                return nil
            }

            return total + amount
        }) else {
            return .unknown
        }

        if netAmount < 0 {
            return .sent
        }

        if netAmount > 0 {
            return .received
        }

        return .unknown
    }
}

private extension TransactionRowEffect {
    init(
        effect: WalletTransactionEffect,
        account: Account,
        direction: TransactionRowModel.Direction
    ) {
        let token = effect.balance?.token
        let payloadToken: TokenTransferPayload? = token == nil ? try? effect.rawPayload?.decoded() : nil
        let decimals = token?.decimalsCount
            ?? payloadToken?.tokenDecimal.flatMap(UInt8.init)
            ?? account.blockchain.nativeToken.decimals
        let rawAmount = effect.amount.flatMap { Decimal(string: $0) }

        let unsignedAmount = rawAmount.map { $0.scaled(by: decimals) }

        amount = Self.signedAmount(
            unsignedAmount,
            effect: effect,
            accountAddress: account.address,
            direction: direction
        )

        assetClass = Self.assetClass(effect, blockchain: account.blockchain)
        assetIdentifier = effect.assetIdentifier
        id = effect.stableId
        imageURL = token?.imageURL
        kind = effect.kind.rawValue
        recipient = effect.recipient
        sender = effect.sender
        symbol = token?.symbol
            ?? payloadToken?.tokenSymbol
            ?? Self.foreignAssetIdentifier(effect.assetIdentifier, blockchain: account.blockchain)
            ?? account.blockchain.nativeToken.symbol
    }

    /// The effect's asset identifier, or nil when it names the native coin, as Sui's `0x2::sui::SUI` does.
    static func foreignAssetIdentifier(_ identifier: String?, blockchain: Blockchain) -> String? {
        guard let identifier,
              case .sui = blockchain,
              let canonical = try? MoveTypeTag.canonicalCoinType(identifier),
              canonical == (try? MoveTypeTag.canonicalCoinType("0x2::sui::SUI"))
        else {
            return identifier
        }

        return nil
    }

    /// Only ERC-721 transfers are recognizable: their log indexes the token ID as a 4th topic.
    static func assetClass(_ effect: WalletTransactionEffect, blockchain: Blockchain) -> TransactionAssetClass {
        guard case .evm = blockchain,
              effect.kind == .tokenTransfer,
              let log: EVMLogTopics = try? effect.rawPayload?.decoded(),
              log.topics.count == 4 else {
            return .token
        }

        return .nft(tokenId: log.topics[3])
    }

    static func signedAmount(
        _ amount: Decimal?,
        effect: WalletTransactionEffect,
        accountAddress: String,
        direction: TransactionRowModel.Direction
    ) -> Decimal? {
        guard let amount else {
            return nil
        }

        switch direction {
        case .signedAmounts:
            return amount
        case .addresses, .ownedAddresses:
            let isSender = isOwnAddress(effect.sender, accountAddress)
            let isRecipient = isOwnAddress(effect.recipient, accountAddress)

            switch (isSender, isRecipient) {
            case (true, false):
                return -amount
            case (false, true):
                return amount
            default:
                return amount
            }
        }
    }
}

/// `rawPayload` of an EVM log-derived effect.
private struct EVMLogTopics: Decodable {
    let topics: [String]
}

/// Token metadata Etherscan and Blockscout keep in a token transfer's `rawPayload`.
private struct TokenTransferPayload: Decodable {
    let tokenDecimal: String?
    let tokenSymbol: String?
}

private extension Decimal {
    /// Smallest-unit integer → whole units.
    func scaled(by decimals: UInt8) -> Decimal {
        self * Decimal(sign: .plus, exponent: -Int(decimals), significand: 1)
    }
}

/// Whether `address` is the account's own. TON addresses are compared by workchain and hash, since one account has
/// several textual forms (raw, bounceable, test-only) and indexers differ in case; others by case-insensitive text.
private func isOwnAddress(_ address: String?, _ accountAddress: String) -> Bool {
    guard let address else {
        return false
    }

    if let lhs = try? TonAddress(string: address), let rhs = try? TonAddress(string: accountAddress) {
        return lhs.workchain == rhs.workchain && lhs.hash == rhs.hash
    }

    return address.caseInsensitiveCompare(accountAddress) == .orderedSame
}
