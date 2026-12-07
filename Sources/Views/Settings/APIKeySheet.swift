//
//  APIKeySheet.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 08.12.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import SwiftUI
import WalletKit

// MARK: - APIKeySetting

/// An optional API key kept in `UserDefaults`, with its Settings texts.
struct APIKeySetting: Identifiable {
    let defaultsKey: String
    /// Below the row on the settings page.
    let footer: LocalizedStringResource
    /// Above the field in the sheet.
    let note: LocalizedStringResource
    let title: LocalizedStringResource

    var id: String { defaultsKey }

    static let coinGecko = APIKeySetting(
        defaultsKey: CoinGeckoPriceSource.apiKeyDefaultsKey,
        footer: .settingsCoinGeckoKeyFooter,
        note: .settingsCoinGeckoKeyFooter,
        title: .settingsCoingeckoDemoApiKey
    )

    /// The key `blockchain`'s data sources take; `nil` if they take none.
    static func forBlockchain(_ blockchain: Blockchain) -> APIKeySetting? {
        switch blockchain {
        case .aptos:
            APIKeySetting(
                defaultsKey: "AptosAPIKey",
                footer: .settingsAptosKeyFooter,
                note: .settingsAptosKeyFooter,
                title: .settingsAptosLabsApiKey
            )
        case let .cardano(network):
            APIKeySetting(
                defaultsKey: network == .mainnet ? "BlockfrostMainnetProjectID" : "BlockfrostPreprodProjectID",
                footer: .settingsBlockfrostFooter(blockchain.displayName),
                note: .settingsBlockfrostFooter(blockchain.displayName),
                title: .settingsBlockfrostProjectId
            )
        case .evm(.custom):
            nil
        case .evm:
            APIKeySetting(
                defaultsKey: EtherscanTransactionHistorySource.apiKeyDefaultsKey,
                footer: .settingsEtherscanKeyFooter,
                note: .settingsEtherscanKeyNote,
                title: .settingsEtherscanApiKey
            )
        case .tron:
            APIKeySetting(
                defaultsKey: "TronGridAPIKey",
                footer: .settingsTronGridKeyFooter,
                note: .settingsTronGridKeyFooter,
                title: .settingsTrongridApiKey
            )
        case .bitcoin, .solana, .sui, .ton:
            nil
        }
    }
}

// MARK: - APIKeyRow

/// The key's title, and Configured or Optional; opens its sheet.
struct APIKeyRow: View {
    let setting: APIKeySetting
    let onEdit: (APIKeySetting) -> Void

    @AppStorage private var value: String

    init(setting: APIKeySetting, onEdit: @escaping (APIKeySetting) -> Void) {
        self.setting = setting
        self.onEdit = onEdit
        _value = AppStorage(wrappedValue: "", setting.defaultsKey)
    }

    var body: some View {
        Button {
            onEdit(setting)
        } label: {
            LabeledContent {
                HStack(spacing: 6) {
                    Text(value.isEmpty ? .settingsOptional : .settingsConfigured)

                    Image(systemName: "chevron.right")
                        .style(isIOS ? .smallIcon : .disclosure, foreground: .phoneSecondaryLabel)
                }
            } label: {
                Text(setting.title)
                    .foregroundStyle(Color.phoneLabel)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("settings-api-key-row")
    }
}

// MARK: - APIKeySheet

/// Edits an API key; an empty value removes it.
struct APIKeySheet: View {
    let setting: APIKeySetting

    @State private var value: String

    @Environment(\.dismiss) private var dismiss

    init(setting: APIKeySetting) {
        self.setting = setting
        _value = State(initialValue: UserDefaults.standard.string(forKey: setting.defaultsKey) ?? "")
    }

    var body: some View {
        if isIOS {
            Form {
                Section {
                    field
                } footer: {
                    Text(setting.note)
                }
            }
            .phoneSheet(
                setting.title,
                onCancel: { dismiss() },
                confirmTitle: .commonSave,
                confirmId: "api-key-save-button",
                onConfirm: save
            )
            .presentationDetents([.medium])
        } else {
            VStack(alignment: .leading, spacing: 16) {
                Text(setting.title)
                    .style(.largeHeader, foreground: .primary)

                Text(setting.note)
                    .style(.medium, foreground: .secondary)

                field
                    .textFieldStyle(.roundedBorder)

                HStack {
                    Spacer()

                    Button(.commonCancel) { dismiss() }
                        .keyboardShortcut(.cancelAction)

                    Button(.commonSave, action: save)
                        .keyboardShortcut(.defaultAction)
                        .accessibilityIdentifier("api-key-save-button")
                }
            }
            .padding(20)
            .frame(width: 440)
        }
    }

    private var field: some View {
        HStack {
            TextField(String(localized: setting.title), text: $value, prompt: Text(.settingsOptional))
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .onSubmit(save)
                .accessibilityIdentifier("api-key-field")

            if !value.isEmpty {
                Button {
                    value = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Color.phoneSecondaryLabel)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(.settingsClear))
            }
        }
    }

    private func save() {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmed.isEmpty {
            UserDefaults.standard.removeObject(forKey: setting.defaultsKey)
        } else {
            UserDefaults.standard.set(trimmed, forKey: setting.defaultsKey)
        }

        dismiss()
    }
}

// MARK: - Settings Layout

/// Gray note under a settings group.
struct SettingsFootnote: View {
    private let text: LocalizedStringResource

    init(_ text: LocalizedStringResource) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .style(isIOS ? .caption : .small, foreground: .secondary)
    }
}

/// A Mac settings page: its header above the form. iOS shows the form alone.
struct SettingsPageLayout<Header: View, Content: View>: View {
    private let header: Header
    private let content: Content

    init(@ViewBuilder header: () -> Header, @ViewBuilder content: () -> Content) {
        self.header = header()
        self.content = content()
    }

    var body: some View {
        #if os(macOS)
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 28)
                .padding(.top, 20)

            content
        }
        #else
        content
        #endif
    }
}

#Preview("API Key") {
    APIKeySheet(setting: .coinGecko)
}
