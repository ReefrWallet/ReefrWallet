//
//  AccountTabChips.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 03.11.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import SwiftUI

enum AccountTab: String, CaseIterable, Identifiable {
    case addresses
    case approvals
    case balances
    case defi
    case nfts
    case staking
    case tokens
    case transactions

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .addresses: "list.number"
        case .approvals: "checkmark.shield"
        case .balances: "chart.pie"
        case .defi: "chart.line.uptrend.xyaxis"
        case .nfts: "photo.on.rectangle"
        case .staking: "lock"
        case .tokens: "circle.hexagongrid"
        case .transactions: "arrow.left.arrow.right"
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .addresses: .accountDetailsAddresses
        case .approvals: .accountDetailsApprovals
        case .balances: .accountDetailsBalances
        case .defi: .accountDetailsDefi
        case .nfts: .accountDetailsNfts
        case .staking: .accountDetailsStaking
        case .tokens: .accountDetailsTokens
        case .transactions: .accountDetailsTransactions
        }
    }
}

#if os(iOS)
/// Mail-style category chips: the selected one is an accent-colored capsule with its title filling the free width,
/// the rest are icon-only. Chips that don't fit scroll off the trailing edge.
struct AccountTabChips: View {
    let tabs: [AccountTab]

    @Binding var selection: AccountTab

    @State private var iconWidths: [AccountTab: CGFloat] = [:]
    @State private var labelWidths: [AccountTab: CGFloat] = [:]

    var body: some View {
        GeometryReader { proxy in
            let available = proxy.size.width - 2 * Self.horizontalInset
            let spacing = CGFloat(tabs.count - 1) * Self.spacing

            let selectedWidth = max(
                Self.compactWidth,
                2 * Self.labelInset + (labelWidths[selection] ?? 0),
                available - spacing - CGFloat(tabs.count - 1) * Self.compactWidth
            )

            ScrollViewReader { reader in
                ScrollView(.horizontal) {
                    HStack(spacing: Self.spacing) {
                        ForEach(tabs) { tab in
                            chip(tab, width: tab == selection ? selectedWidth : Self.compactWidth)
                                .id(tab)
                        }
                    }
                    .animation(.snappy, value: selection)
                }
                .contentMargins(.horizontal, Self.horizontalInset, for: .scrollContent)
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .onChange(of: selection) {
                    withAnimation(.snappy) {
                        reader.scrollTo(selection)
                    }
                }
            }
        }
        .frame(height: Self.height)
        .padding(.vertical, 8)
    }

    private static let compactWidth: CGFloat = 56
    private static let height: CGFloat = 44
    private static let horizontalInset: CGFloat = 16
    private static let labelInset: CGFloat = 16
    private static let spacing: CGFloat = 8

    private func chip(_ tab: AccountTab, width: CGFloat) -> some View {
        let isSelected = tab == selection

        return Button {
            selection = tab
        } label: {
            HStack(spacing: 6) {
                Image(systemName: tab.systemImage)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { iconWidths[tab] = $0 }

                Text(tab.title)
                    .lineLimit(1)
                    .opacity(isSelected ? 1 : 0)
            }
            .style(.headline, foreground: isSelected ? .white : .primary)
            .fixedSize()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { labelWidths[tab] = $0 }
            .padding(.leading, isSelected ? Self.labelInset : (Self.compactWidth - (iconWidths[tab] ?? 0)) / 2)
            .frame(width: width, height: Self.height, alignment: .leading)
            .background {
                Capsule()
                    .fill(isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary.opacity(0.15)))
            }
            .clipShape(Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(tab.title))
        .accessibilityIdentifier("account-tab-\(tab.rawValue)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
#endif
