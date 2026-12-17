//
//  NetworkTabs.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 08.12.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import SwiftUI
import WalletKit

#if os(iOS)
/// Segmented network tabs with the selection in the accent color, which the system control doesn't take on iOS 26.
struct NetworkTabs: View {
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
