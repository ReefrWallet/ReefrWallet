//
//  ExplorerSheet.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 08.12.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import SwiftUI

// MARK: - ExplorerSheet

/// iPhone picker for the preferred explorer.
struct ExplorerSheet: View {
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
