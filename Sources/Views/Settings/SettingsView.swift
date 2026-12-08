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

/// A Settings page: General or one blockchain's.
enum SettingsPage: Hashable {
    case blockchain(Blockchain)
    case general
    case keyStores
}

// MARK: - SettingsView

/// General settings and key stores, then every mainnet and each other network that has accounts.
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
        .frame(
            minWidth: 720, idealWidth: 760, maxWidth: .infinity,
            minHeight: 480, idealHeight: 560, maxHeight: .infinity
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

    @ViewBuilder
    var blockchainRows: some View {
        let counts = accountCounts

        ForEach(Blockchain.settingsList(accountChains: Set(counts.keys)), id: \.self) { blockchain in
            #if os(macOS)
            SettingsBlockchainRow(blockchain: blockchain, accountCount: counts[blockchain, default: 0])
                .tag(SettingsPage.blockchain(blockchain))
            #else
            NavigationLink(value: SettingsPage.blockchain(blockchain)) {
                SettingsBlockchainRow(blockchain: blockchain, accountCount: counts[blockchain, default: 0])
            }
            #endif
        }
    }

    @ViewBuilder
    func page(_ page: SettingsPage) -> some View {
        switch page {
        case let .blockchain(blockchain):
            BlockchainSettingsView(blockchain: blockchain)
                .id(blockchain)
        case .general:
            GeneralSettingsView()
        case .keyStores:
            KeyStoresSettingsView()
        }
    }

    var accountCounts: [Blockchain: Int] {
        accounts.reduce(into: [:]) { counts, account in
            counts[account.blockchain.blockchain, default: 0] += 1
        }
    }
}

// MARK: - SettingsBlockchainRow

/// Logo, "Sui Mainnet", and how many accounts the chain has.
struct SettingsBlockchainRow: View {
    /// Matches the main sidebar's logos on Mac.
    static let logoSize: CGFloat = isIOS ? 20 : 16

    let blockchain: Blockchain
    let accountCount: Int

    var body: some View {
        HStack(spacing: 4) {
            Label {
                Text(verbatim: blockchain.displayName)
                    .style(isIOS ? .large : nil, foreground: .phoneLabel)
                    .lineLimit(1)
            } icon: {
                blockchain.logoImage
                    .resizable()
                    .scaledToFit()
                    .frame(width: Self.logoSize, height: Self.logoSize)
            }

            Spacer()

            Group {
                if isIOS {
                    Text(.settingsAccountCount(accountCount))
                } else {
                    Text(verbatim: "\(accountCount)")
                }
            }
            .style(isIOS ? .caption : .small, foreground: .phoneSecondaryLabel)
        }
        .accessibilityIdentifier("settings-blockchain-row")
    }
}

// MARK: - Blockchain + Settings

extension Blockchain {
    /// Every mainnet, plus the testnets and other EVM chains in `accountChains`, by name.
    static func settingsList(accountChains: Set<Blockchain>) -> [Blockchain] {
        let mainnets = allMainnets.filter { !$0.isCustomEVM }
        let others = accountChains.subtracting(mainnets)
        return (mainnets + others).sorted()
    }

    /// `Mainnet`, `Preprod testnet` or `Chain ID 8217`.
    var settingsNetworkName: String {
        if case let .evm(.custom(chainId)) = self {
            return String(localized: .settingsChainId(String(chainId)))
        }

        guard !isMainnet, !networkName.localizedCaseInsensitiveContains("testnet") else {
            return networkName
        }

        return String(localized: .settingsTestnetName(networkName))
    }
}

#Preview {
    SettingsView()
}
