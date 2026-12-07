//
//  TransferParametersView.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 15.09.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import SwiftData
import SwiftUI
import WalletKit

// MARK: - TransferParametersView

/// The From row and one section per recipient. Only Cardano takes several
/// recipients (Penpot: Screens / Transaction / Cardano); it shows From apart.
struct TransferParametersView {
    let account: Account

    let nativeFeeReserve: BigUInt?

    @Binding var drafts: [TransferRecipientDraft]
    @Binding var extras: TransferExtras
    /// Why the form can't proceed yet; `nil` when it can.
    @Binding var issue: String?
    /// One per recipient, in order.
    @Binding var parameters: [TransferParameters]?
    /// The first recipient's token, even while the rest of the form is invalid.
    @Binding var token: Token

    @State var addressBookDraftId: UUID?

    @Query var accountBalances: [BalanceModel]

    init(
        account: Account,
        nativeFeeReserve: BigUInt?,
        drafts: Binding<[TransferRecipientDraft]>,
        extras: Binding<TransferExtras>,
        issue: Binding<String?>,
        parameters: Binding<[TransferParameters]?>,
        token: Binding<Token>
    ) {
        self.account = account
        self.nativeFeeReserve = nativeFeeReserve
        _drafts = drafts
        _extras = extras
        _issue = issue
        _parameters = parameters
        _token = token

        guard let accountId = account.id else {
            preconditionFailure()
        }

        let predicate = #Predicate<BalanceModel> { item in
           item.account.id == accountId
        }

        _accountBalances = Query(filter: predicate)
    }
}

// MARK: - View

extension TransferParametersView: View {
    var body: some View {
        Group {
            if account.blockchain.supportsMultipleRecipients {
                ParameterSection {
                    FromRow(account: account)
                }

                ForEach($drafts) { $draft in
                    ParameterSection(sectionTitle(for: draft)) {
                        recipientRows($draft)

                        if drafts.count > 1 {
                            removeRow(.transferParametersRemoveRecipient, id: "transfer-remove-recipient-button") {
                                onRemove(draft)
                            }
                        }
                    }
                }
            } else if let draft = $drafts.first {
                // Penpot drops the title above the Data section.
                ParameterSection(
                    account.blockchain.supportsTransferCallData ? nil : String(localized: .transferParametersTransfer)
                ) {
                    FromRow(account: account)
                    recipientRows(draft)
                }

                if account.blockchain.supportsTransferCallData {
                    extrasSections
                }
            }
        }
        .onChange(of: drafts.first?.balanceId, initial: true) {
            onSelectFirstBalance()
        }
        .onChange(of: validatedParameters, initial: true) { _, newValue in
            parameters = newValue
        }
        .onChange(of: validationIssue, initial: true) { _, newValue in
            issue = newValue
        }
    }
}

// MARK: - Callbacks

extension TransferParametersView {
    func onRemove(_ draft: TransferRecipientDraft) {
        drafts.removeAll { $0.id == draft.id }
    }

    func onSelectFirstBalance() {
        if let balance = drafts.first.flatMap(balance(for:)) {
            token = balance.token
        }
    }
}

// MARK: - Logic

extension TransferParametersView {
    /// The Data section's bytes; `nil` while it is hidden, empty or not hexadecimal.
    var callData: Data? {
        callDataHex.flatMap { try? Data(hexString: $0) }.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// The Data section's text without whitespace; `nil` while it is hidden or empty.
    var callDataHex: String? {
        guard let hex = extras.callDataText?.filter({ !$0.isWhitespace }), !hex.isEmpty else {
            return nil
        }

        return hex
    }

    /// Call data must be hexadecimal and goes only with the native token, as the call's value.
    var extrasIssue: String? {
        guard callDataHex != nil else {
            return nil
        }

        guard callData != nil else {
            return String(localized: .transferParametersIssueCallDataInvalid)
        }

        guard drafts.first.flatMap(balance(for:))?.token.isNativeToken != false else {
            return String(localized: .transferParametersIssueCallDataToken(account.blockchain.nativeToken.symbol))
        }

        return nil
    }

    var isAddNoteShown: Bool {
        account.blockchain.supportsTransferNote && extras.noteText == nil
    }

    var nativeBalance: Balance? {
        accountBalances
            .first { $0.token.isNativeToken }
            .flatMap { try? Balance(model: $0) }
    }

    /// The Note section's text; `nil` while it is hidden or empty.
    var note: String? {
        guard let note = extras.noteText, !note.isEmpty else {
            return nil
        }

        return note
    }

    var receiverLabel: String {
        let label: LocalizedStringResource = account.blockchain.supportsMultipleRecipients
            ? .transferParametersRecipient
            : .transferParametersReceiver

        return String(localized: label)
    }

    var receiverPrompt: String {
        account.blockchain.recipientPrompt
    }

    /// Non-nil only when every recipient's address and amount validate, and
    /// together they fit the balances: the signal that the transfer can proceed.
    var validatedParameters: [TransferParameters]? {
        guard validationIssue == nil else {
            return nil
        }

        let parameters = drafts.compactMap { draft in
            balance(for: draft).map { balance in
                TransferParameters(
                    balance: balance,
                    callData: callData,
                    cardanoRecipientLovelace: isCardanoNativeAsset(draft) ? draft.cardanoRecipientLovelaceText : nil,
                    decimalAmount: draft.decimalAmountText,
                    note: note,
                    recipient: draft.receiverText
                )
            }
        }

        return parameters.count == drafts.count && !parameters.isEmpty ? parameters : nil
    }

    /// What keeps the recipients from validating, if anything, prefixed with
    /// the recipient's section title when there are several.
    var validationIssue: String? {
        for draft in drafts {
            guard let balance = balance(for: draft) else {
                continue
            }

            if let issue = amountIssue(draft, balance: balance) ?? addressIssue(draft) {
                guard drafts.count > 1 else {
                    return issue
                }

                return String(localized: .transferParametersRecipientIssue(sectionTitle(for: draft), issue))
            }
        }

        return totalsIssue ?? extrasIssue
    }

    func addressIssue(_ draft: TransferRecipientDraft) -> String? {
        guard account.blockchain.isValidRecipient(draft.receiverText) else {
            return String(localized: .transferParametersIssueReceiverInvalid)
        }

        return nil
    }

    func amountIssue(_ draft: TransferRecipientDraft, balance: Balance) -> String? {
        // A contract call may send nothing.
        guard let amount = Decimal(string: draft.decimalAmountText), amount > 0 || amount == 0 && callData != nil else {
            return String(localized: .transferParametersIssueAmountInvalid)
        }

        guard balance.decimalAmount >= amount else {
            return String(localized: .transferParametersIssueAmountExceedsBalance)
        }

        // Reject amounts that don't map exactly to a positive base-unit integer.
        // e.g. 0.0000001 USDC (6 decimals) scales to 0.1 base units → invalid.
        let scaled = NSDecimalNumber(decimal: amount * Self.multiplier(decimals: balance.token.decimalsCount))
        let handler = NSDecimalNumberHandler(
            roundingMode: .down, scale: 0,
            raiseOnExactness: false, raiseOnOverflow: false,
            raiseOnUnderflow: false, raiseOnDivideByZero: false
        )

        guard scaled == scaled.rounding(accordingToBehavior: handler) else {
            return String(localized: .transferParametersIssueAmountPrecision)
        }

        guard !isCardanoNativeAsset(draft) || UInt64(draft.cardanoRecipientLovelaceText) != nil else {
            return String(localized: .transferParametersIssueRecipientLovelaceInvalid)
        }

        return nil
    }

    func balance(for draft: TransferRecipientDraft) -> Balance? {
        accountBalances
            .first { $0.id == draft.balanceId }
            .flatMap { try? Balance(model: $0) }
    }

    func isCardanoNativeAsset(_ draft: TransferRecipientDraft) -> Bool {
        guard case .cardano = account.blockchain else {
            return false
        }

        return !(balance(for: draft)?.token.isNativeToken ?? true)
    }

    /// The balance left for `draft`: its token's balance less what the other
    /// recipients send of it, and for the native token the fee and the ADA
    /// carried by native-asset outputs.
    func maxSendableAmount(for draft: TransferRecipientDraft) -> String {
        guard let balance = balance(for: draft) else {
            return "0"
        }

        var available = balance.decimalAmount - spent(of: balance, excluding: draft.id)

        if balance.token.isNativeToken, let reserve = nativeFeeReserve {
            let reserve = Decimal(string: reserve.description) ?? 0
            available -= reserve / Self.multiplier(decimals: balance.token.decimalsCount)
        }

        return "\(max(available, 0))"
    }

    func sectionTitle(for draft: TransferRecipientDraft) -> String {
        guard drafts.count > 1, let index = drafts.firstIndex(where: { $0.id == draft.id }) else {
            return String(localized: .transferParametersTransfer)
        }

        return String(localized: .transferParametersRecipientNumber(index + 1))
    }

    /// What the recipients other than `excludedId` take from `balance`. Cardano
    /// native-asset outputs also carry ADA from the native balance.
    func spent(of balance: Balance, excluding excludedId: UUID? = nil) -> Decimal {
        drafts
            .filter { $0.id != excludedId }
            .reduce(Decimal(0)) { total, draft in
                var total = total

                if draft.balanceId == balance.id {
                    total += Decimal(string: draft.decimalAmountText) ?? 0
                }

                if balance.token.isNativeToken, isCardanoNativeAsset(draft) {
                    let lovelace = Decimal(string: draft.cardanoRecipientLovelaceText) ?? 0
                    total += lovelace / Self.multiplier(decimals: 6)
                }

                return total
            }
    }

    /// Several recipients can each fit a balance yet overdraw it together.
    var totalsIssue: String? {
        guard drafts.count > 1 else {
            return nil
        }

        let balances = drafts.compactMap(balance(for:)) + [nativeBalance].compactMap(\.self)

        guard balances.allSatisfy({ spent(of: $0) <= $0.decimalAmount }) else {
            return String(localized: .transferParametersIssueAmountExceedsBalance)
        }

        return nil
    }

    static func multiplier(decimals: UInt8) -> Decimal {
        (0..<decimals).reduce(Decimal(1)) { result, _ in result * 10 }
    }
}
