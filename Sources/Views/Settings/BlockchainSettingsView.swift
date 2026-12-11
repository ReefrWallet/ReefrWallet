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

    init?(model: AccountModel) {
        guard let account = try? Account(model: model) else {
            return nil
        }

        self.account = account
        id = model.persistentModelID
        isWatchOnly = model.keyStore.isWatchOnly
        keyStoreName = model.keyStore.name
    }

    /// "Key store · Account", as in transfer sheets.
    var title: String {
        "\(keyStoreName) · \(account.name)"
    }
}

// MARK: - BlockchainSettingsView

/// One blockchain's networks as tabs, each with its explorer, API key, and accounts with their RPC endpoints.
struct BlockchainSettingsView {
    /// The blockchain's mainnet, or "Other EVM".
    let blockchain: Blockchain
    let networks: [Blockchain]

    @Query private var allAccounts: [AccountModel]

    @State private var editedKey: APIKeySetting?
    @State private var errorMessage: String?
    @State private var isAddAccountPresented = false
    @State private var removingAccount: SettingsAccountEntry?
    @State private var rpcAccount: SettingsAccountEntry?
    @State private var selectedNetwork: Blockchain
    @State private var selection: PersistentIdentifier?

    @Environment(\.dismiss) private var dismiss

    #if os(iOS)
    @State private var editMode = EditMode.inactive
    #endif

    init(blockchain: Blockchain, networks: [Blockchain]) {
        self.blockchain = blockchain
        self.networks = networks
        _selectedNetwork = State(initialValue: networks.first ?? blockchain)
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
            AccountSettingsSheet(entry: entry)
        }
        .onChange(of: network) {
            selection = nil
        }
        .onChange(of: networks.isEmpty) { _, isEmpty in
            // "Other EVM" lost its last account.
            if isEmpty, isIOS {
                dismiss()
            }
        }
        .sheet(isPresented: $isAddAccountPresented) {
            AddAccountView(blockchain: network)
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
    /// The selected network tab.
    var network: Blockchain {
        networks.contains(selectedNetwork) ? selectedNetwork : networks.first ?? blockchain
    }

    /// Mac page header.
    var title: some View {
        HStack(spacing: 12) {
            blockchain.logoImage
                .resizable()
                .scaledToFit()
                .frame(width: 32, height: 32)

            Text(verbatim: blockchain.name)
                .style(.title, foreground: .phoneLabel)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// iPhone navigation bar title: logo and name, between Back and Edit.
    var navigationTitle: some View {
        HStack(spacing: 8) {
            blockchain.logoImage
                .resizable()
                .scaledToFit()
                .frame(width: 24, height: 24)

            Text(verbatim: blockchain.name)
                .style(.headline, foreground: .phoneLabel)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    var networkPicker: some View {
        let selection = Binding(get: { network }, set: { selectedNetwork = $0 })

        #if os(iOS)
        return NetworkTabs(networks: networks, selection: selection)
            .accessibilityIdentifier("settings-network-picker")
        #else
        return Picker(selection: selection) {
            ForEach(networks, id: \.self) { network in
                Text(verbatim: network.settingsNetworkName)
                    .tag(network)
            }
        } label: {
            Text(.settingsNetwork)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("settings-network-picker")
        #endif
    }

    /// Endpoint and API key rows; the key's note goes below them.
    var apiSettings: [APIKeySetting] {
        APIKeySetting.all(for: network)
    }

    @ViewBuilder
    var apiSettingsFooter: some View {
        if let setting = apiSettings.last {
            SettingsFootnote(setting.footer)
        }
    }

    /// "Network Settings" heads the first section: the explorer's, else the API settings'.
    @ViewBuilder
    var apiSettingsHeader: some View {
        if explorers.isEmpty {
            Text(.settingsNetworkSettings)
        }
    }

    var apiSettingRows: some View {
        ForEach(apiSettings) { setting in
            APIKeyRow(setting: setting) { editedKey = $0 }
        }
    }

    var explorers: [BlockExplorer] {
        BlockExplorer.options(for: network)
    }

    var explorerRow: some View {
        PreferredExplorerRow(blockchain: network, explorers: explorers)
            .id(network)
    }

    var entries: [SettingsAccountEntry] {
        allAccounts.filter { $0.blockchain.blockchain == network }.sorted().compactMap(SettingsAccountEntry.init(model:))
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
            if !explorers.isEmpty {
                Section {
                    explorerRow
                } header: {
                    Text(.settingsNetworkSettings)
                } footer: {
                    SettingsFootnote(.settingsPreferredExplorerNote)
                }
            }

            if !apiSettings.isEmpty {
                Section {
                    apiSettingRows
                } header: {
                    apiSettingsHeader
                } footer: {
                    apiSettingsFooter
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
                    Text(.settingsNoAccountsOnNetwork(blockchain.name, network.settingsNetworkName))
                        .style(.body, foreground: .phoneSecondaryLabel)
                }
            }
        }
        .sheetBar(edge: .top) {
            networkPicker
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
        }
        .environment(\.editMode, $editMode)
        .animation(.default, value: editMode)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                navigationTitle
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
        #endif
    }

    func phoneAccountRow(_ entry: SettingsAccountEntry) -> some View {
        Button {
            rpcAccount = entry
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: entry.account.name)
                        .style(.largeSemibold, foreground: .phoneLabel)
                        .lineLimit(1)

                    Text(verbatim: entry.keyStoreName)
                        .style(.caption, foreground: .phoneSecondaryLabel)
                        .lineLimit(1)
                }
                .layoutPriority(1)

                Spacer(minLength: 0)

                Text(verbatim: entry.account.displayAddress)
                    .style(.phoneMono, foreground: .phoneSecondaryLabel)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 110, alignment: .trailing)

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
            VStack(alignment: .leading, spacing: 12) {
                title
                networkPicker
                    .fixedSize()
            }
        } content: {
            Form {
                if !explorers.isEmpty {
                    Section {
                        explorerRow
                    } header: {
                        Text(.settingsNetworkSettings)
                    } footer: {
                        SettingsFootnote(.settingsPreferredExplorerNote)
                    }
                }

                if !apiSettings.isEmpty {
                    Section {
                        apiSettingRows
                    } header: {
                        apiSettingsHeader
                    } footer: {
                        apiSettingsFooter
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
                Text(.settingsNoAccountsOnNetwork(blockchain.name, network.settingsNetworkName))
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

// MARK: - NetworkTabs

#if os(iOS)
/// Segmented network tabs with the selection in the accent color, which the system control doesn't take on iOS 26.
private struct NetworkTabs: View {
    let networks: [Blockchain]

    @Binding var selection: Blockchain

    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 0) {
            ForEach(networks, id: \.self) { network in
                tab(network)
            }
        }
        .padding(3)
        .background(.secondary.opacity(0.15), in: .capsule)
        .animation(.snappy, value: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(.settingsNetwork))
    }

    private func tab(_ network: Blockchain) -> some View {
        let isSelected = network == selection

        return Button {
            selection = network
        } label: {
            Text(verbatim: network.settingsNetworkName)
                .style(.calloutHeader, foreground: isSelected ? .white : .primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 34)
                .background {
                    if isSelected {
                        Capsule()
                            .fill(Color.accentColor)
                            .matchedGeometryEffect(id: "selection", in: namespace)
                    }
                }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
#endif

// MARK: - PreferredExplorerRow

/// The network's explorer pick: a pop-up on Mac, a row opening `ExplorerSheet` on iPhone.
private struct PreferredExplorerRow: View {
    let explorers: [BlockExplorer]

    @AppStorage private var explorerRawValue: String
    @State private var isSheetPresented = false

    init(blockchain: Blockchain, explorers: [BlockExplorer]) {
        self.explorers = explorers
        _explorerRawValue = AppStorage(wrappedValue: "", BlockExplorer.defaultsKey(for: blockchain))
    }

    var body: some View {
        #if os(macOS)
        Picker(selection: explorer) {
            ForEach(explorers) { explorer in
                Text(verbatim: explorer.name).tag(explorer)
            }
        } label: {
            Text(.settingsPreferredExplorer)
        }
        .accessibilityIdentifier("settings-explorer-picker")
        #else
        Button {
            isSheetPresented = true
        } label: {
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
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("settings-explorer-row")
        .sheet(isPresented: $isSheetPresented) {
            ExplorerSheet(explorers: explorers, selection: explorer)
        }
        #endif
    }

    private var explorer: Binding<BlockExplorer> {
        Binding(
            get: {
                let stored = BlockExplorer(rawValue: explorerRawValue)
                return stored.flatMap { explorers.contains($0) ? $0 : nil } ?? explorers[0]
            },
            set: { explorerRawValue = $0.rawValue }
        )
    }
}
