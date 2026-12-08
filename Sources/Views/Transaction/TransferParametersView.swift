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

// MARK: - TransferParameters

/// A fully validated transfer to one recipient. Non-nil ⇒ the from/to/token/amount part
/// of the form is ready to proceed.
struct TransferParameters: Equatable {
    let balance: Balance
    /// Tron only: ABI-encoded data calling the recipient contract.
    var callData: Data?
    let cardanoRecipientLovelace: String?
    let decimalAmount: String
    /// Tron only: the transaction's note.
    var note: String?
    let recipient: String
}

// MARK: - TransferExtras

/// The optional Data and Note sections of a Tron transfer, as typed. `nil` hides a section.
struct TransferExtras: Equatable {
    var callDataText: String?
    var noteText: String?
}

// MARK: - TransferRecipientDraft

/// One recipient's fields as typed.
struct TransferRecipientDraft: Equatable, Identifiable {
    let id = UUID()
    var balanceId: PersistentIdentifier?
    var cardanoRecipientLovelaceText = ""
    var decimalAmountText = "0"
    var receiverText = ""
}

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

    @State private var addressBookDraftId: UUID?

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

// MARK: - Subviews

private extension TransferParametersView {
    /// An iOS Add Data or Add Note row.
    func addRow(_ title: LocalizedStringResource, id: String, action: @escaping () -> Void) -> some View {
        Button(String(localized: title), action: action)
            .frame(maxWidth: .infinity)
            // The separator below starts at the row's edge, not at the centered title.
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            .accessibilityIdentifier(id)
    }

    func amountRow(_ draft: Binding<TransferRecipientDraft>) -> some View {
        ParameterRow(String(localized: .commonAmount)) {
            HStack {
                TextField("", text: draft.decimalAmountText)
                    .accessibilityIdentifier("transfer-amount-field")

                Button {
                    draft.wrappedValue.decimalAmountText = maxSendableAmount(for: draft.wrappedValue)
                } label: {
                    Image(.max16)
                }
                .buttonStyle(.borderless)
                .help(.transferParametersMaximumAmount)
            }
        }
    }

    var callDataSection: some View {
        ParameterSection(String(localized: .transferParametersData)) {
            extraField(text: $extras.callDataText, prompt: .transferParametersDataPrompt, id: "transfer-data-field")
                .autocorrectionDisabled()
#if os(iOS)
                .textInputAutocapitalization(.never)
#endif

            removeRow(.transferParametersRemoveData, id: "transfer-remove-data-button") {
                extras.callDataText = nil
            }
        }
    }

    @ViewBuilder
    func cardanoRecipientLovelaceRow(_ draft: Binding<TransferRecipientDraft>) -> some View {
        if isCardanoNativeAsset(draft.wrappedValue) {
            ParameterRow(String(localized: .transferParametersRecipientLovelace)) {
                TextField("", text: draft.cardanoRecipientLovelaceText)
            }
        }
    }

    func extraField(text: Binding<String?>, prompt: LocalizedStringResource, id: String) -> some View {
        let text = Binding {
            text.wrappedValue ?? ""
        } set: {
            text.wrappedValue = $0
        }

        return TextField("", text: text, prompt: Text(prompt), axis: .vertical)
            .lineLimit(3, reservesSpace: true)
            .labelsHidden()
            .accessibilityIdentifier(id)
    }

    /// Penpot: Data before Note on iOS, with consecutive Add rows in one section; Note before Data on Mac,
    /// where Add Data and Add Note are sheet buttons.
    @ViewBuilder
    var extrasSections: some View {
#if os(iOS)
        if extras.callDataText != nil {
            callDataSection
        }

        if extras.callDataText == nil || isAddNoteShown {
            ParameterSection {
                if extras.callDataText == nil {
                    addRow(.transferParametersAddData, id: "transfer-add-data-button") {
                        withSectionAnimation { extras.callDataText = "" }
                    }
                }

                if isAddNoteShown {
                    addRow(.transferParametersAddNote, id: "transfer-add-note-button") {
                        withSectionAnimation { extras.noteText = "" }
                    }
                }
            }
        }

        if extras.noteText != nil {
            noteSection
        }
#else
        if extras.noteText != nil {
            noteSection
        }

        if extras.callDataText != nil {
            callDataSection
        }
#endif
    }

    var noteSection: some View {
        ParameterSection(String(localized: .transferParametersNote)) {
            extraField(text: $extras.noteText, prompt: .transferParametersNotePrompt, id: "transfer-note-field")

            removeRow(.transferParametersRemoveNote, id: "transfer-remove-note-button") {
                extras.noteText = nil
            }
        }
    }

    func receiverRow(_ draft: Binding<TransferRecipientDraft>) -> some View {
        let id = draft.wrappedValue.id
        let isAddressBookPresented = Binding {
            addressBookDraftId == id
        } set: { isPresented in
            addressBookDraftId = isPresented ? id : nil
        }

        return ParameterRow(receiverLabel) {
            HStack {
                TextField("", text: draft.receiverText, prompt: Text(verbatim: receiverPrompt))
                    .accessibilityIdentifier("transfer-receiver-field")

                Button {
                    addressBookDraftId = id
                } label: {
                    Image(systemName: "book")
                }
                .buttonStyle(.borderless)
                .help(.transferParametersFillFromAddressBook)
            }

            // On the row: an iOS `Section` repeats its modifiers on every row.
            .sheet(isPresented: isAddressBookPresented) {
                AddressBookView(account: account) { draft.wrappedValue.receiverText = $0 }
            }
        }
    }

    /// A centered row on iOS, a trailing button on Mac. Animates the removal on iOS.
    func removeRow(_ title: LocalizedStringResource, id: String, action: @escaping () -> Void) -> some View {
        HStack {
#if os(macOS)
            Spacer()
#endif

            Button(String(localized: title)) {
                withSectionAnimation(action)
            }
#if os(iOS)
            .frame(maxWidth: .infinity)
#endif
            .accessibilityIdentifier(id)
        }
    }

    @ViewBuilder
    func recipientRows(_ draft: Binding<TransferRecipientDraft>) -> some View {
        tokenRow(draft)
        amountRow(draft)
        cardanoRecipientLovelaceRow(draft)
        receiverRow(draft)
    }

    func tokenRow(_ draft: Binding<TransferRecipientDraft>) -> some View {
        // A new token makes the amount for the previous one meaningless.
        let selection = Binding {
            draft.wrappedValue.balanceId
        } set: { balanceId in
            draft.wrappedValue.balanceId = balanceId
            draft.wrappedValue.decimalAmountText = "0"
        }

        let picker = Picker(selection: selection) {
            ForEach(accountBalances, id: \.self) { balance in
                Text(verbatim: balance.token.symbol)
                    .tag(balance.id as PersistentIdentifier?)
            }
        } label: {
            EmptyView()
        }
        .labelsHidden()

#if os(iOS)
        // Not `ParameterRow`: `LabeledContent` centers the label on both lines and dims the picker.
        return VStack(alignment: .trailing, spacing: 4) {
            HStack {
                Text(.commonToken)

                Spacer()

                picker
                    .tint(.accentColor)
            }

            tokenBalance(draft.wrappedValue)
        }
#else
        return ParameterRow(String(localized: .commonToken)) {
            VStack(alignment: .leading, spacing: 4) {
                picker
                tokenBalance(draft.wrappedValue)
            }
        }
#endif
    }

    @ViewBuilder
    func tokenBalance(_ draft: TransferRecipientDraft) -> some View {
        if let balance = balance(for: draft) {
            Text(verbatim: "Balance: \(balance.decimalAmount) \(balance.token.symbol)")
                .style(.small, foreground: .secondary)
        }
    }
}

// MARK: - Callbacks

private extension TransferParametersView {
    func onRemove(_ draft: TransferRecipientDraft) {
        drafts.removeAll { $0.id == draft.id }
    }

    func onSelectFirstBalance() {
        if let balance = drafts.first.flatMap(balance(for:)) {
            token = balance.token
        }
    }
}
