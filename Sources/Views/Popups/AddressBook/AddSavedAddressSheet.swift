//
//  AddSavedAddressSheet.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 04.12.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import SwiftUI
import WalletKit

/// Adds a titled address, with an optional comment, to a blockchain's address book.
struct AddSavedAddressSheet: View {
    let blockchain: Blockchain

    @State private var address = ""
    @State private var comment = ""
    @State private var errorMessage: String?
    @State private var title = ""

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if isIOS {
                Form {
                    Section {
                        fields
                    }
                }
                .phoneSheet(
                    .addressBookAddNewAddress,
                    onCancel: { dismiss() },
                    confirmTitle: .commonAdd,
                    confirmId: "add-saved-address-submit-button",
                    isConfirmEnabled: isAddEnabled,
                    onConfirm: submit
                )
            } else {
                macBody
            }
        }
        .alert(
            .addressBookAddNewAddress,
            isPresented: Binding(get: { errorMessage != nil }, set: { _ in errorMessage = nil })
        ) {
            Button(.commonOk) {}
        } message: {
            Text(verbatim: errorMessage ?? "")
        }
    }
}

// MARK: - Subviews

private extension AddSavedAddressSheet {
    @ViewBuilder
    var fields: some View {
        field(.addressBookTitleField, text: $title, prompt: Text(.addressBookRequired))
            .accessibilityIdentifier("add-saved-address-title-field")

        field(.addressBookAddress, text: $address, prompt: Text(verbatim: blockchain.recipientPrompt))
            .autocorrectionDisabled()
            #if os(iOS)
            .textInputAutocapitalization(.never)
            #endif
            .accessibilityIdentifier("add-saved-address-address-field")

        field(.addressBookComment, text: $comment, prompt: Text(.addressBookOptional))
            .accessibilityIdentifier("add-saved-address-comment-field")
    }

    var macBody: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(.addressBookAddNewAddress)
                .style(.largeHeader, foreground: .primary)

            Form {
                fields
            }
            .formStyle(.columns)

            HStack {
                Spacer()

                Button(.commonCancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)

                Button(.commonAdd) { submit() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!isAddEnabled)
                    .accessibilityIdentifier("add-saved-address-submit-button")
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    /// Label on the left; the field fills the rest, trailing-aligned on iOS.
    func field(_ label: LocalizedStringResource, text: Binding<String>, prompt: Text) -> some View {
        #if os(iOS)
        LabeledContent {
            TextField(String(localized: label), text: text, prompt: prompt)
                .multilineTextAlignment(.trailing)
                .onSubmit(submit)
        } label: {
            Text(label)
        }
        #else
        TextField(String(localized: label), text: text, prompt: prompt)
            .textFieldStyle(.roundedBorder)
            .onSubmit(submit)
        #endif
    }
}

// MARK: - Logic

private extension AddSavedAddressSheet {
    var isAddEnabled: Bool {
        !trimmedTitle.isEmpty && blockchain.isValidRecipient(trimmedAddress)
    }

    var trimmedAddress: String {
        address.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var trimmedTitle: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func submit() {
        guard isAddEnabled else {
            return
        }

        Task {
            do {
                let comment = comment.trimmingCharacters(in: .whitespacesAndNewlines)
                let databaseService = DI.injectOrFail(DatabaseService.self)

                try await databaseService.insertSavedAddress(
                    address: trimmedAddress,
                    blockchain: blockchain,
                    comment: comment,
                    title: trimmedTitle
                )

                dismiss()
            } catch ReefrError.alreadyExists {
                errorMessage = String(localized: .addressBookAlreadySaved)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

#Preview("Add New Address") {
    AddSavedAddressSheet(blockchain: .evm(.ethereum(.mainnet)))
}
