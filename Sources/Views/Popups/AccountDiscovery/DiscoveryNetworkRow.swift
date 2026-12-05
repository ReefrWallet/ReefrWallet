//
//  DiscoveryNetworkRow.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 05.12.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import SwiftUI
import WalletKit

/// The chain's color logo, as in the sidebar.
struct ChainLogo: View {
    let blockchain: Blockchain

    var body: some View {
        blockchain.logoImage
            .resizable()
            .scaledToFit()
            .frame(width: isIOS ? 24 : 16, height: isIOS ? 24 : 16)
            .accessibilityHidden(true)
    }
}

/// A network's scan: logo, name, an explanation when it fell short, and its
/// status. A running scan offers Stop: always on iOS, on hover on Mac.
struct DiscoveryNetworkRow: View {
    let row: AccountDiscoveryModel.Row
    let canRetry: Bool
    let canStop: Bool
    let onRetry: () -> Void
    let onStop: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 8) {
            ChainLogo(blockchain: row.series.blockchain)

            VStack(alignment: .leading, spacing: isIOS ? 2 : 1) {
                Text(verbatim: row.series.displayName)
                    .style(isIOS ? .large : nil, foreground: .primary)

                if let explanation {
                    explanation.text
                        .style(isIOS ? .caption : .small, foreground: explanation.color)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityActions {
                if canStop {
                    Button(action: onStop) {
                        Text(.accountDiscoveryStop)
                    }
                }
            }

            Spacer(minLength: 8)

            status
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(minHeight: explanation == nil ? (isIOS ? 56 : 46) : (isIOS ? 70 : 54))
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }
}

private extension DiscoveryNetworkRow {
    var explanation: (text: Text, color: Color)? {
        switch row.progress {
        case .completed(partial: true):
            (Text(.accountDiscoveryPartial), .caution)
        case let .failed(reason):
            (Text(verbatim: reason), .negative)
        case let .skipped(reason):
            (Text(verbatim: reason), .secondary)
        case .completed, .notFinished, .scanning, .waiting:
            nil
        }
    }

    var showsStop: Bool {
        canStop && (isIOS || isHovered)
    }

    var retryButton: some View {
        Button(action: onRetry) {
            Text(.accountDiscoveryRetry)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.sheetButton)
    }

    /// Not finished shows a caution label here, with Retry in review.
    @ViewBuilder
    var status: some View {
        if row.progress == .notFinished {
            HStack(spacing: 8) {
                Text(.accountDiscoveryNotFinished)
                    .style(isIOS ? .caption : .small, foreground: .caution)

                if canRetry {
                    retryButton
                }
            }
        } else if canRetry {
            retryButton
        } else {
            switch row.progress {
            case .completed:
                statusText(Text(.accountDiscoveryFoundCount(row.found.count)))
            case let .scanning(checked):
                HStack(spacing: 8) {
                    statusText(Text(.accountDiscoveryChecked(checked)))

                    // On Mac Stop takes the spinner's place.
                    if isIOS || !showsStop {
                        ProgressView()
                            .controlSize(.small)
                            .frame(width: isIOS ? 20 : 16, height: isIOS ? 20 : 16)
                    }

                    if showsStop {
                        stopButton
                    }
                }

            case .waiting:
                HStack(spacing: 8) {
                    statusText(Text(.accountDiscoveryWaiting))

                    if showsStop {
                        stopButton
                    }
                }

            case .failed, .notFinished, .skipped:
                EmptyView()
            }
        }
    }

    var stopButton: some View {
        Button(action: onStop) {
            Image(systemName: "xmark.circle.fill")
                .style(isIOS ? .headline : .large, foreground: .secondary)
                .frame(minWidth: isIOS ? 44 : 16, minHeight: isIOS ? 44 : 16)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(Text(.accountDiscoveryStop))
        // The row's accessibility action stops it.
        .accessibilityHidden(true)
    }

    func statusText(_ text: Text) -> some View {
        text
            .style(isIOS ? .caption : .small, foreground: .secondary)
    }
}
