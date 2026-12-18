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
                ParameterSection {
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
