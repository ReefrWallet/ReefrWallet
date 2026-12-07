//
//  BlockchainSettingsView.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 08.12.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import SwiftData
import SwiftUI
import WalletKit

// MARK: - SettingsAccountEntry

/// An account row on a blockchain's settings page.
struct SettingsAccountEntry: Identifiable {
    let account: Account
    let id: PersistentIdentifier
    let isWatchOnly: Bool
    let keyStoreName: String

    /// "Key store · Account", as in transfer sheets.
    var title: String {
        "\(keyStoreName) · \(account.name)"
    }
}

// MARK: - BlockchainSettingsView

/// One blockchain's explorer and API key, and its accounts with their RPC endpoints.
struct BlockchainSettingsView {
    let blockchain: Blockchain

    @Query private var accounts: [AccountModel]
    @AppStorage private var explorerRawValue: String

    @State private var editedKey: APIKeySetting?
    @State private var errorMessage: String?
    @State private var isAddAccountPresented = false
    @State private var isExplorerSheetPresented = false
    @State private var removingAccount: SettingsAccountEntry?
    @State private var rpcAccount: SettingsAccountEntry?
    @State private var selection: PersistentIdentifier?

    #if os(iOS)
    @State private var editMode = EditMode.inactive
    #endif

    init(blockchain: Blockchain) {
        self.blockchain = blockchain

        let serializedBlockchain = (try? blockchain.asJSONString()) ?? ""
        _accounts = Query(filter: #Predicate<AccountModel> { $0.blockchain.serialized == serializedBlockchain })
        _explorerRawValue = AppStorage(wrappedValue: "", BlockExplorer.defaultsKey(for: blockchain))
    }
}

// MARK: - View

extension BlockchainSettingsView: View {
    var body: some View {
        Group {
            if isIOS {
                phoneBody
            } else {
                macBody
            }
        }
        .sheet(item: $editedKey) { setting in
            APIKeySheet(setting: setting)
        }
        .sheet(item: $rpcAccount) { entry in
            AccountRPCSheet(entry: entry)
        }
        .sheet(isPresented: $isAddAccountPresented) {
            AddAccountView(blockchain: blockchain)
                .hardwareKeyPromptHost()
        }
        .alert(.sidebarDeleteAccountTitle, isPresented: isRemoveAlertPresented, presenting: removingAccount) { entry in
            Button(.sidebarDelete, role: .destructive) {
                remove(entry)
            }

            Button(.commonCancel, role: .cancel) {}
        } message: { entry in
            Text(
                entry.isWatchOnly
                    ? .sidebarDeleteWatchOnlyAccountMessage(entry.account.name)
                    : .sidebarDeleteAccountMessage(entry.account.name, entry.keyStoreName)
            )
        }
        .alert(.commonRequestFailed, isPresented: isErrorPresented) {
            Button(.commonOk) {}
        } message: {
            Text(verbatim: errorMessage ?? "")
        }
    }
}

// MARK: - Common

private extension BlockchainSettingsView {
    var header: some View {
        HStack(spacing: 12) {
            blockchain.logoImage
                .resizable()
                .scaledToFit()
                .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: blockchain.name)
                    .style(.title, foreground: .phoneLabel)

                Text(verbatim: blockchain.settingsNetworkName)
                    .style(.caption, foreground: .phoneSecondaryLabel)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// iPhone navigation bar title: logo, chain and network.
    var navigationHeader: some View {
        HStack(spacing: 8) {
            blockchain.logoImage
                .resizable()
                .scaledToFit()
                .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: blockchain.name)
                    .style(.largeSemibold, foreground: .phoneLabel)

                Text(verbatim: blockchain.settingsNetworkName)
                    .style(.caption, foreground: .phoneSecondaryLabel)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    var hasNetworkSettings: Bool {
        !explorers.isEmpty || apiKey != nil
    }

    @ViewBuilder
    var networkSettingsFooter: some View {
        if let apiKey {
            SettingsFootnote(apiKey.footer)
        }
    }

    var apiKey: APIKeySetting? {
        APIKeySetting.forBlockchain(blockchain)
    }

    var explorers: [BlockExplorer] {
        BlockExplorer.options(for: blockchain)
    }

    var explorer: Binding<BlockExplorer> {
        Binding(
            get: {
                let stored = BlockExplorer(rawValue: explorerRawValue)
                return stored.flatMap { explorers.contains($0) ? $0 : nil } ?? explorers[0]
            },
            set: { explorerRawValue = $0.rawValue }
        )
    }

    var explorerLabel: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(.settingsPreferredExplorer)
                .foregroundStyle(Color.phoneLabel)

            Text(.settingsPreferredExplorerNote)
                .style(isIOS ? .caption : .small, foreground: .phoneSecondaryLabel)
        }
    }

    var entries: [SettingsAccountEntry] {
        accounts.sorted().compactMap { model in
            guard let account = try? Account(model: model) else {
                return nil
            }

            return SettingsAccountEntry(
                account: account,
                id: model.persistentModelID,
                isWatchOnly: model.keyStore.isWatchOnly,
                keyStoreName: model.keyStore.name
            )
        }
    }

    var isErrorPresented: Binding<Bool> {
        Binding(get: { errorMessage != nil }, set: { _ in errorMessage = nil })
    }

    var isRemoveAlertPresented: Binding<Bool> {
        Binding(get: { removingAccount != nil }, set: { _ in removingAccount = nil })
    }

    var isEditing: Bool {
        #if os(iOS)
        editMode.isEditing
        #else
        false
        #endif
    }

    var selectedEntry: SettingsAccountEntry? {
        entries.first { $0.id == selection }
    }

    func remove(_ entry: SettingsAccountEntry) {
        if selection == entry.id {
            selection = nil
        }

        Task {
            do {
                try await DI.injectOrFail(AccountService.self).deleteAccount(entry.account)
            } catch {
                printError("\(entry.account.name): \(error)")
                errorMessage = error.localizedDescription
            }
        }
    }
}

// MARK: - iOS

private extension BlockchainSettingsView {
    @ViewBuilder
    var phoneBody: some View {
        #if os(iOS)
        let entries = entries

        List {
            if hasNetworkSettings {
                Section {
                    if !explorers.isEmpty {
                        Button {
                            isExplorerSheetPresented = true
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(.settingsPreferredExplorer)
                                        .foregroundStyle(Color.phoneLabel)

                                    Spacer(minLength: 8)

                                    Text(verbatim: explorer.wrappedValue.name)
                                        .foregroundStyle(Color.phoneSecondaryLabel)
                                        .lineLimit(1)

                                    Image(systemName: "chevron.right")
                                        .style(.smallIcon, foreground: .phoneSecondaryLabel)
                                }

                                Text(.settingsPreferredExplorerNote)
                                    .style(.caption, foreground: .phoneSecondaryLabel)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("settings-explorer-row")
                    }

                    if let apiKey {
                        APIKeyRow(setting: apiKey) { editedKey = $0 }
                    }
                } header: {
                    Text(.settingsNetworkSettings)
                } footer: {
                    networkSettingsFooter
                }
            }

            Section(.settingsAccounts) {
                ForEach(entries) { entry in
                    phoneAccountRow(entry)
                }
                .onDelete { offsets in
                    removingAccount = offsets.first.map { entries[$0] }
                }

                if editMode.isEditing {
                    EditModeButton(kind: .add, accessibilityLabel: .commonAddAccount, title: .settingsAddAccountRow) {
                        isAddAccountPresented = true
                    }
                    .deleteDisabled(true)
                    .accessibilityIdentifier("settings-add-account-button")
                } else if entries.isEmpty {
                    Text(.settingsNoAccountsOnNetwork)
                        .style(.body, foreground: .phoneSecondaryLabel)
                }
            }
        }
        .environment(\.editMode, $editMode)
        .animation(.default, value: editMode)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                navigationHeader
            }

            ToolbarItem(placement: .primaryAction) {
                if editMode.isEditing {
                    Button(.commonDone) { editMode = .inactive }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("settings-edit-button")
                } else {
                    Button(.commonEdit) { editMode = .active }
                        .accessibilityIdentifier("settings-edit-button")
                }
            }
        }
        .sheet(isPresented: $isExplorerSheetPresented) {
            ExplorerSheet(explorers: explorers, selection: explorer)
        }
        #endif
    }

    func phoneAccountRow(_ entry: SettingsAccountEntry) -> some View {
        Button {
            rpcAccount = entry
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: entry.title)
                        .style(.largeSemibold, foreground: .phoneLabel)

                    Text(verbatim: entry.account.displayAddress)
                        .style(.caption, foreground: .phoneSecondaryLabel)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 0)

                if !isEditing {
                    Image(systemName: "chevron.right")
                        .style(.smallIcon, foreground: .phoneSecondaryLabel)
                }
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!isEditing)
        .accessibilityIdentifier("settings-account-row")
    }
}

// MARK: - macOS

private extension BlockchainSettingsView {
    @ViewBuilder
    var macBody: some View {
        #if os(macOS)
        SettingsPageLayout {
            header
        } content: {
            Form {
                if hasNetworkSettings {
                    Section {
                        if !explorers.isEmpty {
                            Picker(selection: explorer) {
                                ForEach(explorers) { explorer in
                                    Text(verbatim: explorer.name).tag(explorer)
                                }
                            } label: {
                                explorerLabel
                            }
                            .accessibilityIdentifier("settings-explorer-picker")
                        }

                        if let apiKey {
                            APIKeyRow(setting: apiKey) { editedKey = $0 }
                        }
                    } header: {
                        Text(.settingsNetworkSettings)
                    } footer: {
                        networkSettingsFooter
                    }
                }

                Section(.settingsAccounts) {
                    accountsTable
                }
            }
            .formStyle(.grouped)
        }
        #endif
    }

    @ViewBuilder
    var accountsTable: some View {
        #if os(macOS)
        let entries = entries

        VStack(spacing: 0) {
            if entries.isEmpty {
                Text(.settingsNoAccountsOnNetwork)
                    .style(.medium, foreground: .secondary)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .padding(.horizontal, 10)
            } else {
                Table(entries, selection: $selection) {
                    TableColumn(.commonAccount) { entry in
                        Text(verbatim: entry.account.name)
                            .fontWeight(.semibold)
                            .lineLimit(1)
                    }

                    TableColumn(.settingsKeyStore) { entry in
                        Text(verbatim: entry.keyStoreName)
                            .lineLimit(1)
                    }

                    TableColumn(.addressBookAddress) { entry in
                        Text(verbatim: entry.account.displayAddress)
                            .style(.smallMono)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(entry.account.displayAddress)
                    }
                }
                .tableStyle(.inset(alternatesRowBackgrounds: false))
                .scrollDisabled(true)
                .frame(height: CGFloat(entries.count) * 30 + 32)
                .contextMenu(forSelectionType: PersistentIdentifier.self) { _ in
                } primaryAction: { ids in
                    rpcAccount = entries.first { ids.contains($0.id) }
                }
                .onDeleteCommand {
                    removingAccount = selectedEntry
                }
                .accessibilityIdentifier("settings-accounts-table")
            }

            Divider()

            listButtons
        }
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .overlay {
            RoundedRectangle(cornerRadius: 5)
                .strokeBorder(.separator)
        }
        #endif
    }

    var listButtons: some View {
        HStack(spacing: 0) {
            Button {
                isAddAccountPresented = true
            } label: {
                Image(systemName: "plus")
                    .frame(width: 24, height: 22)
                    .contentShape(Rectangle())
            }
            .help(.commonAddAccount)
            .accessibilityIdentifier("settings-add-account-button")

            Divider()
                .frame(height: 14)

            Button {
                removingAccount = selectedEntry
            } label: {
                Image(systemName: "minus")
                    .frame(width: 24, height: 22)
                    .contentShape(Rectangle())
            }
            .disabled(selectedEntry == nil)
            .help(.commonRemove)
            .accessibilityIdentifier("settings-remove-account-button")

            Divider()
                .frame(height: 14)

            Spacer()

            Button(.settingsAccountSettings) {
                rpcAccount = selectedEntry
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(selectedEntry == nil)
            .padding(.trailing, 4)
            .accessibilityIdentifier("settings-account-settings-button")
        }
        .buttonStyle(.borderless)
        .frame(height: 26)
    }
}

// MARK: - ExplorerSheet

/// iPhone picker for the preferred explorer.
private struct ExplorerSheet: View {
    let explorers: [BlockExplorer]
    @Binding var selection: BlockExplorer

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                ForEach(explorers) { explorer in
                    Button {
                        selection = explorer
                        dismiss()
                    } label: {
                        HStack {
                            Text(verbatim: explorer.name)
                                .foregroundStyle(Color.phoneLabel)

                            Spacer()

                            if explorer == selection {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.tint)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .phoneSheet(.settingsPreferredExplorer, onCancel: { dismiss() })
        .presentationDetents([.medium])
    }
}
