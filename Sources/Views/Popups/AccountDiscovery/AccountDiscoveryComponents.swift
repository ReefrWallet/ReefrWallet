//
//  AccountDiscoveryComponents.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 05.12.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import SwiftUI
import WalletKit

extension Color {
    /// Surface Grouped: the iOS sheet behind the cards.
    static var discoveryBackground: Color {
#if os(iOS)
        Color(uiColor: .systemGroupedBackground)
#else
        Color(nsColor: .windowBackgroundColor)
#endif
    }

    static var discoverySeparator: Color {
#if os(iOS)
        Color(uiColor: .separator)
#else
        Color(nsColor: .separatorColor)
#endif
    }

    /// Surface: cards, and the iOS footer before OS 26.
    static var discoverySurface: Color {
#if os(iOS)
        Color(uiColor: .secondarySystemGroupedBackground)
#else
        Color(nsColor: .controlBackgroundColor)
#endif
    }
}

/// A rounded, outlined group of rows.
struct DiscoveryCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.discoverySurface, in: .rect(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color.discoverySeparator)
        }
    }
}

struct DiscoverySeparator: View {
    var body: some View {
        Color.discoverySeparator
            .frame(height: 1)
    }
}

extension View {
    /// A bar scrolling content passes under, with the soft scroll edge effect on OS 26.
    @ViewBuilder
    func discoveryBar(edge: VerticalEdge, @ViewBuilder content: () -> some View) -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            safeAreaBar(edge: edge, spacing: 0, content: content)
                .scrollEdgeEffectStyle(.soft, for: edge == .top ? .top : .bottom)
        } else {
            safeAreaInset(edge: edge, spacing: 0) {
                content()
                    .background(isIOS ? Color.discoverySurface : Color.discoveryBackground)
            }
        }
    }
}

/// The label first, the control at the trailing edge: a checkbox on Mac, a switch on iOS.
struct TrailingToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.label
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)

            Toggle(configuration)
#if os(macOS)
                .toggleStyle(.checkbox)
#endif
                .labelsHidden()
        }
    }
}

extension ButtonBorderShape {
    /// Sheet actions: capsules on iOS, the system shape on Mac.
    static var sheetButton: ButtonBorderShape {
        isIOS ? .capsule : .automatic
    }
}

extension ToggleStyle where Self == TrailingToggleStyle {
    static var trailing: TrailingToggleStyle { TrailingToggleStyle() }
}

extension DiscoverySeries {
    /// Chain name and variant, e.g. `Bitcoin · Taproot`.
    var displayName: String {
        [blockchain.name, variantName].compactMap(\.self).joined(separator: " · ")
    }

    /// The variant shown next to the chain name: script type or curve, when the chain has several.
    var variantName: String? {
        switch blockchain {
        case .bitcoin:
            scriptType == .p2tr ? "Taproot" : "Native SegWit"
        case .aptos, .sui:
            curve == .secp256k1 ? "secp256k1" : "Ed25519"
        default:
            nil
        }
    }
}
