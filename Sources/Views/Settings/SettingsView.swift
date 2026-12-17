//
//  SettingsView.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 12.02.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import SwiftData
import SwiftUI
import WalletKit

// MARK: - SettingsPage

/// A Settings page: General, Key Stores or one blockchain's.
enum SettingsPage: Hashable {
    case blockchain(Blockchain)
    case general
    case keyStores
}

// MARK: - SettingsView

/// General settings and key stores, then every blockchain, and "Other EVM" if it has accounts.
struct SettingsView: View {
    @Query private var accounts: [AccountModel]

    @State private var selection: SettingsPage? = .general

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        #if os(macOS)
        NavigationSplitView {
            List(selection: $selection) {
                generalRow
                    .tag(SettingsPage.general)

                keyStoresRow
                    .tag(SettingsPage.keyStores)

                Section(.settingsBlockchains) {
                    blockchainRows
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 280)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            page(selection ?? .general)
        }
        .onChange(of: Blockchain.settingsList(accountChains: accountChains)) { _, list in
            // "Other EVM" leaves the list with its last account.
            if case let .blockchain(blockchain) = selection, !list.contains(blockchain) {
                selection = .general
            }
        }
        .frame(
            minWidth: 720,
            idealWidth: 760,
            maxWidth: .infinity,
            minHeight: 480,
            idealHeight: 560,
            maxHeight: .infinity
        )
        #else
        NavigationStack {
            List {
                Section {
                    NavigationLink(value: SettingsPage.general) {
                        generalRow
                    }
                    .accessibilityIdentifier("settings-general-row")

                    NavigationLink(value: SettingsPage.keyStores) {
                        keyStoresRow
                    }
                    .accessibilityIdentifier("settings-key-stores-row")
                }

                Section(.settingsBlockchains) {
                    blockchainRows
                }
            }
            .navigationTitle(.commonSettings)
            .navigationDestination(for: SettingsPage.self, destination: page)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(.commonDone) { dismiss() }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("settings-done-button")
                }
            }
        }
        #endif
    }
}

// MARK: - Subviews

private extension SettingsView {
    var generalRow: some View {
        Label {
            Text(.settingsGeneral)
                .style(isIOS ? .large : nil)
        } icon: {
            Image(systemName: "gearshape.fill")
                .resizable()
                .scaledToFit()
                .foregroundStyle(.secondary)
                // The gear fills its box; the round logos only look as large at this size.
                .frame(width: SettingsBlockchainRow.logoSize * 0.8, height: SettingsBlockchainRow.logoSize * 0.8)
                .frame(width: SettingsBlockchainRow.logoSize, height: SettingsBlockchainRow.logoSize)
        }
    }

    var keyStoresRow: some View {
        Label {
            Text(.sidebarKeyStores)
                .style(isIOS ? .large : nil)
        } icon: {
            KeyStore.Kind.local.icon()
                .resizable()
                .scaledToFit()
                .frame(width: SettingsBlockchainRow.logoSize, height: SettingsBlockchainRow.logoSize)
                .foregroundStyle(.secondary)
        }
    }

    var blockchainRows: some View {
        ForEach(Blockchain.settingsList(accountChains: accountChains), id: \.self) { blockchain in
            #if os(macOS)
            SettingsBlockchainRow(blockchain: blockchain)
                .tag(SettingsPage.blockchain(blockchain))
            #else
            NavigationLink(value: SettingsPage.blockchain(blockchain)) {
                SettingsBlockchainRow(blockchain: blockchain)
            }
            #endif
        }
    }

    @ViewBuilder
    func page(_ page: SettingsPage) -> some View {
        switch page {
        case let .blockchain(blockchain):
            BlockchainSettingsView(
                blockchain: blockchain,
                networks: blockchain.settingsNetworks(accountChains: accountChains)
            )
            .id(blockchain)
        case .general:
            GeneralSettingsView()
        case .keyStores:
            KeyStoresSettingsView()
        }
    }

    var accountChains: Set<Blockchain> {
        Set(accounts.map(\.blockchain.blockchain))
    }
}

// MARK: - SettingsBlockchainRow

/// Logo and "Sui".
struct SettingsBlockchainRow: View {
    /// Matches the main sidebar's logos on Mac.
    static let logoSize: CGFloat = isIOS ? 20 : 16

    let blockchain: Blockchain

    var body: some View {
        Label {
            Text(verbatim: blockchain.name)
                .style(isIOS ? .large : nil, foreground: .phoneLabel)
                .lineLimit(1)
        } icon: {
            blockchain.logoImage
                .resizable()
                .scaledToFit()
                .frame(width: Self.logoSize, height: Self.logoSize)
        }
        .accessibilityIdentifier("settings-blockchain-row")
    }
}

// MARK: - Blockchain + Settings

extension Blockchain {
    /// Every blockchain by its mainnet, by name; "Other EVM" last if `accountChains` has a custom chain.
    static func settingsList(accountChains: Set<Blockchain>) -> [Blockchain] {
        let blockchains = allMainnets
            .filter { !$0.isCustomEVM }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

        guard accountChains.contains(where: \.isCustomEVM) else {
            return blockchains
        }

        return blockchains + [.evm(.custom(1))]
    }

    /// The settings list entry this network belongs to: its blockchain's mainnet, or "Other EVM".
    var settingsFamily: Blockchain {
        isCustomEVM ? .evm(.custom(1)) : allNetworks.first(where: \.isMainnet) ?? self
    }

    /// `Mainnet`, `Preprod` or `Chain ID 8217`.
    var settingsNetworkName: String {
        guard case let .evm(.custom(chainId)) = self else {
            return networkName
        }

        return String(localized: .settingsChainId(String(chainId)))
    }

    /// The network tabs of this settings list entry: every network, or for "Other EVM" the custom chains in `accountChains`.
    func settingsNetworks(accountChains: Set<Blockchain>) -> [Blockchain] {
        guard isCustomEVM else {
            return allNetworks
        }

        return accountChains
            .filter(\.isCustomEVM)
            .sorted { $0.settingsNetworkName.localizedStandardCompare($1.settingsNetworkName) == .orderedAscending }
    }
}

#Preview {
    SettingsView()
}
