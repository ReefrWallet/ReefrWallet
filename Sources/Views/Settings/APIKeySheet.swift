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

/// An optional API key or endpoint kept in `UserDefaults`, with its Settings texts.
struct APIKeySetting: Identifiable {
    /// Set for an endpoint: used while none is stored.
    var defaultURL: URL?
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

    /// The Cardano network's Blockfrost endpoint; `nil` on other chains.
    static func blockfrostURL(for blockchain: Blockchain) -> APIKeySetting? {
        guard let key = blockchain.blockfrostURLDefaultsKey else {
            return nil
        }

        return APIKeySetting(
            defaultURL: blockchain.rpcURL,
            defaultsKey: key,
            footer: .settingsBlockfrostUrlNote,
            note: .settingsBlockfrostUrlNote,
            title: .settingsBlockfrostUrl
        )
    }

    /// `blockchain`'s endpoint and API key rows, in display order.
    static func all(for blockchain: Blockchain) -> [APIKeySetting] {
        [blockfrostURL(for: blockchain), forBlockchain(blockchain)].compactMap { $0 }
    }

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

/// The setting's title, and Configured or Optional (Custom or Default for an endpoint); opens its sheet.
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
                    Text(valueTitle)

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

    private var valueTitle: LocalizedStringResource {
        switch (setting.defaultURL, value.isEmpty) {
        case (nil, true): .settingsOptional
        case (nil, false): .settingsConfigured
        case (_, true): .settingsDefault
        case (_, false): .settingsCustom
        }
    }
}

// MARK: - APIKeySheet

/// Edits an API key or endpoint; an empty value, or the default endpoint, removes it.
struct APIKeySheet: View {
    let setting: APIKeySetting

    @State private var errorMessage: String?
    @State private var value: String

    @Environment(\.dismiss) private var dismiss

    init(setting: APIKeySetting) {
        self.setting = setting
        _value = State(initialValue: UserDefaults.standard.string(forKey: setting.defaultsKey) ?? "")
    }

    var body: some View {
        content
            .alert(
                setting.title,
                isPresented: Binding(get: { errorMessage != nil }, set: { _ in errorMessage = nil })
            ) {
                Button(.commonOk) {}
            } message: {
                Text(verbatim: errorMessage ?? "")
            }
    }

    @ViewBuilder
    private var content: some View {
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
            TextField(String(localized: setting.title), text: $value, prompt: prompt)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                .keyboardType(setting.defaultURL == nil ? .default : .URL)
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

    private var prompt: Text {
        if let defaultURL = setting.defaultURL {
            Text(verbatim: defaultURL.absoluteString)
        } else {
            Text(.settingsOptional)
        }
    }

    private func save() {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)

        if let defaultURL = setting.defaultURL, !trimmed.isEmpty, trimmed != defaultURL.absoluteString {
            guard let url = URL(string: trimmed), url.scheme?.isEmpty == false, url.host()?.isEmpty == false else {
                errorMessage = String(localized: .addAccountInvalidRpcUrl)
                return
            }
        }

        if trimmed.isEmpty || trimmed == setting.defaultURL?.absoluteString {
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

/// A Mac settings page: the form scrolls under its header's material. iOS shows the form alone.
struct SettingsPageLayout<Header: View, Content: View>: View {
    private let header: Header
    private let content: Content

    init(@ViewBuilder header: () -> Header, @ViewBuilder content: () -> Content) {
        self.header = header()
        self.content = content()
    }

    var body: some View {
        #if os(macOS)
        content
            .safeAreaInset(edge: .top, spacing: 0) {
                header
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 28)
                    .padding(.top, 20)
                    .padding(.bottom, 12)
                    .background(.regularMaterial)
            }
        #else
        content
        #endif
    }
}

#Preview("API Key") {
    APIKeySheet(setting: .coinGecko)
}
