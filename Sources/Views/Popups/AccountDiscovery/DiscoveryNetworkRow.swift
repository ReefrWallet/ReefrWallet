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

/// A network's scan: logo, name and its status. A running scan offers
/// Stop: always on iOS, on hover on Mac.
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

            Text(verbatim: row.series.displayName)
                .style(isIOS ? .large : nil, foreground: .primary)
                .layoutPriority(1)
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
        .frame(minHeight: isIOS ? 56 : 46)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }
}

private extension DiscoveryNetworkRow {
    struct Outcome {
        let text: Text
        var color = Color.secondary
        /// Explains the outcome on hover.
        var help: String?
    }

    /// The outcome once the scan ends.
    var outcome: Outcome? {
        switch row.progress {
        case .completed(partial: false):
            Outcome(text: Text(.accountDiscoveryFoundCount(row.found.count)))
        case .completed(partial: true):
            Outcome(
                text: Text(.accountDiscoveryPartlyChecked(row.found.count)),
                color: .caution,
                help: String(localized: .accountDiscoveryPartial)
            )

        case let .failed(reason):
            Outcome(text: Text(.accountDiscoveryFailed), color: .negative, help: reason)
        case .notFinished:
            Outcome(text: Text(.accountDiscoveryNotFinished), color: .caution)
        case let .skipped(reason):
            Outcome(text: Text(verbatim: reason))
        case .scanning, .waiting:
            nil
        }
    }

    var retryButton: some View {
        Button(action: onRetry) {
            Text(.accountDiscoveryRetry)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.sheetButton)
    }

    var showsStop: Bool {
        canStop && (isIOS || isHovered)
    }

    @ViewBuilder
    var status: some View {
        if let outcome {
            HStack(spacing: 8) {
                statusText(outcome.text, color: outcome.color)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(2)
                    .help(outcome.help ?? "")
                    .accessibilityHint(outcome.help ?? "")

                if canRetry {
                    retryButton
                }
            }
        } else if case let .scanning(checked) = row.progress {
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
        } else {
            HStack(spacing: 8) {
                statusText(Text(.accountDiscoveryWaiting))

                if showsStop {
                    stopButton
                }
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

    func statusText(_ text: Text, color: Color = .secondary) -> some View {
        text
            .style(isIOS ? .caption : .small, foreground: color)
    }
}
