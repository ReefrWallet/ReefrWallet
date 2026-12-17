//
//  PreferredExplorerRow.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 08.12.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import SwiftUI
import WalletKit

/// The network's explorer pick: a pop-up on Mac, a row opening `ExplorerSheet` on iPhone.
struct PreferredExplorerRow: View {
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
