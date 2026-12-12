//
//  AccountSettingsSheet.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 08.12.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import SwiftUI
import WalletKit

/// Edits an account's name and RPC node URL. The network's default, or an empty URL field, clears the override.
struct AccountSettingsSheet: View {
    let entry: SettingsAccountEntry

    @State private var errorMessage: String?
    @State private var isSaving = false
    @State private var name: String
    @State private var url: String

    @Environment(\.dismiss) private var dismiss

    init(entry: SettingsAccountEntry) {
        self.entry = entry
        _name = State(initialValue: entry.account.name)
        _url = State(initialValue: entry.account.rpcURLOverride?.absoluteString ?? entry.account.defaultRPCURL)
    }

    var body: some View {
        Group {
            if isIOS {
                Form {
                    Section {
                        accountTitle
                    }

                    Section {
                        nameField
                    } header: {
                        Text(.settingsName)
                    }

                    Section {
                        urlField
                    } header: {
                        Text(.settingsRpcNodeUrl)
                    }
                }
                .phoneSheet(
                    .settingsAccountSettingsTitle,
                    onCancel: { dismiss() },
                    confirmTitle: .commonSave,
                    confirmId: "account-settings-save-button",
                    isConfirmEnabled: !isSaving && !trimmedName.isEmpty,
                    onConfirm: save
                )
                .presentationDetents([.medium, .large])
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    Text(.settingsAccountSettingsTitle)
                        .style(.largeHeader, foreground: .primary)

                    accountTitle

                    VStack(alignment: .leading, spacing: 6) {
                        Text(.settingsName)
                            .style(.mediumHeader, foreground: .primary)

                        nameField
                            .textFieldStyle(.roundedBorder)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text(.settingsRpcNodeUrl)
                            .style(.mediumHeader, foreground: .primary)

                        urlField
                            .textFieldStyle(.roundedBorder)
                    }

                    HStack {
                        Spacer()

                        Button(.commonCancel) { dismiss() }
                            .keyboardShortcut(.cancelAction)

                        Button(.commonSave, action: save)
                            .keyboardShortcut(.defaultAction)
                            .disabled(isSaving || trimmedName.isEmpty)
                            .accessibilityIdentifier("account-settings-save-button")
                    }
                }
                .padding(20)
                .frame(width: 440)
            }
        }
        .alert(
            .settingsAccountSettingsTitle,
            isPresented: Binding(get: { errorMessage != nil }, set: { _ in errorMessage = nil })
        ) {
            Button(.commonOk) {}
        } message: {
            Text(verbatim: errorMessage ?? "")
        }
    }
}

// MARK: - Subviews

private extension AccountSettingsSheet {
    var accountTitle: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: entry.keyStoreName)
                .style(.largeSemibold, foreground: .phoneLabel)

            Text(verbatim: entry.account.displayAddress)
                .style(.caption, foreground: .phoneSecondaryLabel)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    var nameField: some View {
        TextField(String(localized: .settingsName), text: $name)
            .labelsHidden()
            .autocorrectionDisabled()
            .onSubmit(save)
            .accessibilityIdentifier("account-name-field")
    }

    var urlField: some View {
        TextField(
            String(localized: .settingsRpcNodeUrl),
            text: $url,
            prompt: Text(verbatim: entry.account.defaultRPCURL)
        )
            .labelsHidden()
            .autocorrectionDisabled()
            #if os(iOS)
            .textInputAutocapitalization(.never)
            .keyboardType(.URL)
            #endif
            .onSubmit(save)
            .accessibilityIdentifier("rpc-url-field")
    }
}

// MARK: - Logic

private extension AccountSettingsSheet {
    var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func save() {
        let name = trimmedName
        guard !name.isEmpty else {
            return
        }

        let trimmedURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let override: URL?

        if trimmedURL.isEmpty || trimmedURL == entry.account.defaultRPCURL {
            override = nil
        } else {
            guard let parsed = URL(string: trimmedURL),
                  parsed.scheme?.isEmpty == false,
                  parsed.host()?.isEmpty == false
            else {
                errorMessage = String(localized: .addAccountInvalidRpcUrl)
                return
            }

            override = parsed
        }

        let isNameChanged = name != entry.account.name
        let isURLChanged = override != entry.account.rpcURLOverride
        guard isNameChanged || isURLChanged else {
            dismiss()
            return
        }

        isSaving = true

        Task {
            defer { isSaving = false }

            do {
                if isNameChanged {
                    try await DI.injectOrFail(DatabaseService.self).renameAccount(id: entry.id, name: name)
                }

                if isURLChanged {
                    try await DI.injectOrFail(AccountService.self).setRPCURLOverride(override, for: entry.account)
                }

                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

// MARK: - Account + Default RPC

extension Account {
    /// The endpoint the account uses without an override.
    var defaultRPCURL: String {
        if case let .bitcoin(network) = blockchain {
            return network.defaultEndpoint(for: bitcoinBackend ?? .electrum).absoluteString
        }

        return blockchain.configuredRPCURL.absoluteString
    }
}
