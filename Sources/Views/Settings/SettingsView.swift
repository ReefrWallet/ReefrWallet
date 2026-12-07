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
}

// MARK: - SettingsView

/// General settings, then every mainnet and each other network that has accounts.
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

                Section(.settingsBlockchains) {
                    blockchainRows
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 260)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            page(selection ?? .general)
        }
        .frame(minWidth: 680, idealWidth: 720, minHeight: 480, idealHeight: 560)
        #else
        NavigationStack {
            List {
                Section {
                    NavigationLink(value: SettingsPage.general) {
                        generalRow
                    }
                    .accessibilityIdentifier("settings-general-row")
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
                .style(isIOS ? .largeSemibold : .medium)
        } icon: {
            Image(systemName: "gearshape.fill")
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
        }
    }

    var accountCounts: [Blockchain: Int] {
        accounts.reduce(into: [:]) { counts, account in
            counts[account.blockchain.blockchain, default: 0] += 1
        }
    }
}

// MARK: - SettingsBlockchainRow

/// Logo, chain and network names, and how many accounts the chain has.
struct SettingsBlockchainRow: View {
    let blockchain: Blockchain
    let accountCount: Int

    var body: some View {
        HStack(spacing: isIOS ? 12 : 8) {
            blockchain.logoImage
                .resizable()
                .scaledToFit()
                .frame(width: isIOS ? 20 : 16, height: isIOS ? 20 : 16)

            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: blockchain.name)
                    .style(isIOS ? .largeSemibold : .mediumHeader, foreground: .phoneLabel)

                Text(verbatim: blockchain.settingsNetworkName)
                    .style(isIOS ? .caption : .small, foreground: .phoneSecondaryLabel)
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
