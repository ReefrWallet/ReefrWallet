//
//  AccountRPCSheet.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 08.12.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import SwiftUI
import WalletKit

/// Edits an account's RPC node URL. The network's default, or an empty field, clears the override.
struct AccountRPCSheet: View {
    let entry: SettingsAccountEntry

    @State private var errorMessage: String?
    @State private var isSaving = false
    @State private var url: String

    @Environment(\.dismiss) private var dismiss

    init(entry: SettingsAccountEntry) {
        self.entry = entry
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
                        field
                    } header: {
                        Text(.settingsCustomUrl)
                    }
                }
                .phoneSheet(
                    .settingsRpcNodeUrl,
                    onCancel: { dismiss() },
                    confirmTitle: .commonSave,
                    confirmId: "rpc-url-save-button",
                    isConfirmEnabled: !isSaving,
                    onConfirm: save
                )
                .presentationDetents([.medium])
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    Text(.settingsRpcNodeUrl)
                        .style(.largeHeader, foreground: .primary)

                    accountTitle

                    VStack(alignment: .leading, spacing: 6) {
                        Text(.settingsCustomUrl)
                            .style(.mediumHeader, foreground: .primary)

                        field
                            .textFieldStyle(.roundedBorder)
                    }

                    HStack {
                        Spacer()

                        Button(.commonCancel) { dismiss() }
                            .keyboardShortcut(.cancelAction)

                        Button(.commonSave, action: save)
                            .keyboardShortcut(.defaultAction)
                            .disabled(isSaving)
                            .accessibilityIdentifier("rpc-url-save-button")
                    }
                }
                .padding(20)
                .frame(width: 440)
            }
        }
        .alert(
            .settingsRpcNodeUrl,
            isPresented: Binding(get: { errorMessage != nil }, set: { _ in errorMessage = nil })
        ) {
            Button(.commonOk) {}
        } message: {
            Text(verbatim: errorMessage ?? "")
        }
    }
}

// MARK: - Subviews

private extension AccountRPCSheet {
    var accountTitle: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: entry.title)
                .style(.largeSemibold, foreground: .phoneLabel)

            Text(verbatim: entry.account.displayAddress)
                .style(.caption, foreground: .phoneSecondaryLabel)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    var field: some View {
        TextField(
            String(localized: .settingsCustomUrl),
            text: $url,
            prompt: Text(verbatim: entry.account.defaultRPCURL)
        )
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

private extension AccountRPCSheet {
    func save() {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let override: URL?

        if trimmed.isEmpty || trimmed == entry.account.defaultRPCURL {
            override = nil
        } else {
            guard let parsed = URL(string: trimmed),
                  parsed.scheme?.isEmpty == false,
                  parsed.host()?.isEmpty == false
            else {
                errorMessage = String(localized: .addAccountInvalidRpcUrl)
                return
            }

            override = parsed
        }

        guard override != entry.account.rpcURLOverride else {
            dismiss()
            return
        }

        isSaving = true

        Task {
            defer { isSaving = false }

            do {
                try await DI.injectOrFail(AccountService.self).setRPCURLOverride(override, for: entry.account)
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
