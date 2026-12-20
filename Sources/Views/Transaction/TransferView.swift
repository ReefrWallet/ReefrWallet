//
//  TransferView.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 22.02.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import os
import SwiftUI
import WalletKit

// MARK: - TransferView

struct TransferView {
    private let account: Account

    @State private var drafts: [TransferRecipientDraft]
    @State private var error: String?
    @State private var estimatedFees: Fees?
    @State private var extras = TransferExtras()
    @State private var feeEstimationError: String?
    @State private var feeEstimationTask: Task<Void, Never>?
    @State private var fees: Fees?
    @State private var isErrorAlertPresented = false
    /// The error is that the send's result isn't known, so the form must not be sent again.
    @State private var isOutcomeUnknown = false
    /// Why the transfer form can't proceed, from ``TransferParametersView``.
    @State private var issue: String?
    /// One per recipient.
    @State private var parameters: [TransferParameters]?
    /// The send in flight, shown in the prompt popup; `nil` when idle.
    @State private var progress: TransactionProgress?
    @State private var token: Token

    @Environment(\.dismiss) private var dismiss

    init(balance: Balance) {
        account = balance.account
        _drafts = .init(initialValue: [TransferRecipientDraft(balanceId: balance.id)])
        _token = .init(initialValue: balance.token)
    }
}

// MARK: - View

extension TransferView: View {
    var body: some View {
        TransactionSheet(
            title: String(localized: .commonSend),
            confirmTitle: String(localized: .commonSend),
            isConfirmEnabled: isNextButtonEnabled,
            isEstimateFeesEnabled: parameters != nil,
            isProcessing: progress != nil,
            // Penpot: a Cardano fee follows from the transaction's size alone, so it has no Estimate Fees.
            onEstimateFees: account.blockchain.supportsMultipleRecipients ? nil : onEstimateFees,
            secondaryActions: secondaryActions,
            onCancel: onCancel,
            onConfirm: onNext,
            accessibilityIds: .init(confirm: "transfer-next-button", title: "transfer-sheet-title")
        ) {
            TransferParametersView(
                account: account,
                nativeFeeReserve: nativeFeeReserve,
                drafts: $drafts,
                extras: $extras,
                issue: $issue,
                parameters: $parameters,
                token: $token
            )
        } fees: {
            TransactionFeesView(
                blockchain: account.blockchain,
                estimatedFees: estimatedFees,
                // Penpot shows no fee limit for TRX with call data; the builder's default applies.
                isTronFeeLimitEnabled: !token.isNativeToken,
                isTonJettonTransfer: !token.isNativeToken,
                isTronMemoIncluded: !(extras.noteText ?? "").isEmpty,
                warning: issue ?? feeEstimationError ?? estimatedFees?.estimateWarning,
                fees: $fees
            )
        }
        .hardwareKeyPromptHost(progress: progress?.prompt)
        .alert(
            isOutcomeUnknown ? .transferOutcomeUnknownTitle : .transferTransactionFailed,
            isPresented: $isErrorAlertPresented
        ) {
            Button(.commonOk) {
                isErrorAlertPresented = false

                if isOutcomeUnknown {
                    dismiss()
                }
            }
        } message: {
            if let error {
                Text(verbatim: error)
            } else {
                Text(.transferUnknownError)
            }
        }
        .onChange(of: parameters) { _, newValue in
            scheduleFeeEstimation(for: newValue)
        }
    }
}

// MARK: - Callbacks

private extension TransferView {
    func onAddData() {
        withSectionAnimation {
            extras.callDataText = ""
        }
    }

    func onAddNote() {
        withSectionAnimation {
            extras.noteText = ""
        }
    }

    func onAddRecipient() {
        withSectionAnimation {
            drafts.append(TransferRecipientDraft(balanceId: drafts.last?.balanceId))
        }
    }

    func onCancel() {
        dismiss()
    }

    func onEstimateFees() {
        guard let parameters else {
            return
        }

        feeEstimationTask?.cancel()
        feeEstimationError = nil
        feeEstimationTask = Task {
            await estimateFees(for: parameters)
        }
    }

    func onNext() {
        guard let parameters, let fees else {
            return
        }

        Task { @MainActor in
            do {
                try await $progress.track {
                    try await KeyStoreSession.scoped {
                        try await sendTransaction(parameters: parameters, fees: fees)
                    }
                }

                dismiss()
            } catch {
                self.error = error.localizedDescription
                isOutcomeUnknown = error is TransactionOutcomeUnknownError
                isErrorAlertPresented = true
            }
        }
    }
}

// MARK: - Logic

private extension TransferView {
    /// `true` once both transfer parameters and fees are set.
    var isNextButtonEnabled: Bool {
        parameters != nil && fees != nil
    }

    /// Add Recipient for Cardano. Add Data and Add Note for Tron on Mac; iOS has them among the parameters.
    var secondaryActions: [TransactionSheetAction] {
        if account.blockchain.supportsMultipleRecipients {
            return [
                .init(
                    title: String(localized: .transferParametersAddRecipient),
                    accessibilityId: "transfer-add-recipient-button",
                    action: onAddRecipient
                )
            ]
        }

        guard account.blockchain.supportsTransferCallData, !isIOS else {
            return []
        }

        var actions: [TransactionSheetAction] = [
            .init(
                title: String(localized: .transferParametersAddData),
                isEnabled: extras.callDataText == nil,
                accessibilityId: "transfer-add-data-button",
                action: onAddData
            )
        ]

        if account.blockchain.supportsTransferNote {
            actions.append(
                .init(
                    title: String(localized: .transferParametersAddNote),
                    isEnabled: extras.noteText == nil,
                    accessibilityId: "transfer-add-note-button",
                    action: onAddNote
                )
            )
        }

        return actions
    }

    /// Native reserve required by the last fee estimate, if any. Passed to `TransferParametersView`.
    var nativeFeeReserve: BigUInt? {
        estimatedFees?.nativeFeeReserve.flatMap { BigUInt($0) }
    }

    /// Requests a fee estimate for `parameters` from the fee estimation service.
    func fetchFees(for parameters: [TransferParameters]) async throws -> Fees {
        let feeEstimationService = DI.injectOrFail(FeeEstimationService.self)

        if account.blockchain.supportsMultipleRecipients {
            return try await feeEstimationService.estimateCardanoFees(transfers: parameters, account: account)
        }

        guard let parameters = parameters.first else {
            throw ReefrError.invalidData
        }

        return try await feeEstimationService.estimateFees(
            token: parameters.balance.token,
            decimalAmount: parameters.decimalAmount,
            cardanoRecipientLovelace: parameters.cardanoRecipientLovelace,
            recipient: parameters.recipient,
            payload: TransferPayload(callData: parameters.callData, note: parameters.note),
            account: account
        )
    }

    /// Fetches network fees for `parameters`, discarding the result if the
    /// parameters changed while the request was in flight.
    func estimateFees(for parameters: [TransferParameters]) async {
        do {
            let fees = try await fetchFees(for: parameters)

            guard self.parameters == parameters else {
                return
            }

            estimatedFees = fees
        } catch {
            Logger.transactions.error("\(String(describing: error), privacy: .public)")
            estimatedFees = nil

            if !Task.isCancelled, self.parameters == parameters {
                feeEstimationError = String(localized: .transferEstimateFailed(error.localizedDescription))
            }
        }
    }

    /// Re-estimates fees for `parameters`, debounced to absorb rapid keystrokes
    /// before hitting the network. `nil` clears fees immediately, which is what
    /// keeps the Next button disabled while the form is invalid.
    func scheduleFeeEstimation(for parameters: [TransferParameters]?) {
        feeEstimationTask?.cancel()
        feeEstimationTask = nil
        estimatedFees = nil
        feeEstimationError = nil

        guard let parameters else {
            return
        }

        feeEstimationTask = Task {
            do {
                try await Task.sleep(for: .seconds(0.5))
            } catch {
                return // cancelled during the delay
            }

            await estimateFees(for: parameters)
        }
    }

    func sendTransaction(parameters: [TransferParameters], fees: Fees) async throws {
        let databaseService = DI.injectOrFail(DatabaseService.self)

        let keyStore = try await databaseService.fetchKeyStore(id: account.keyStoreId)
        if let keyStore, keyStore.isHardware {
            progress = .signing
        }

        let transactionService = DI.injectOrFail(TransactionService.self)

        let txData: Data

        if account.blockchain.supportsMultipleRecipients {
            txData = try await transactionService.makeCardanoTransaction(transfers: parameters, account: account)
        } else if let parameters = parameters.first {
            txData = try await transactionService.makeTransaction(
                token: parameters.balance.token,
                decimalAmount: parameters.decimalAmount,
                cardanoRecipientLovelace: parameters.cardanoRecipientLovelace,
                recipient: parameters.recipient,
                payload: TransferPayload(callData: parameters.callData, note: parameters.note),
                account: account,
                fees: fees
            )
        } else {
            throw ReefrError.invalidData
        }

        let txSignature = try await transactionService.signTransaction(txData, account: account)

        progress = .sending
        let sent = try await transactionService.sendTransaction(txData, txSignature, account: account)
        Logger.transactions.debug("\(sent.identifier, privacy: .public)")

        guard !sent.isOutcomeUnknown else {
            throw TransactionOutcomeUnknownError()
        }
    }
}
