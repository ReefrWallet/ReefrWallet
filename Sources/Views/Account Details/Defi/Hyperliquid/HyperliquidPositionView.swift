//
//  HyperliquidPositionView.swift
//  Reefr Wallet
//
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import SwiftUI

/// HyperCore Portfolio Value and Unrealized PnL for the account, as a DeFi widget. See ADR-076.
struct HyperliquidPositionView: View {
    let position: HyperliquidPosition?

    init(position: DefiPosition) {
        self.position = try? position.payload.decoded()
    }

    var body: some View {
        if let position {
            DefiWidget(columns: 2) {
                #if os(iOS)
                DefiRow(.defiHyperliquidPortfolioValue) {
                    metricValue(position.portfolioValue, isSigned: false)
                    testnetLabel(position)
                }
                .accessibilityIdentifier("defi-hyperliquid-portfolio-value")

                DefiRow(.defiHyperliquidUnrealizedPnl) {
                    metricValue(position.unrealizedPnl, isSigned: true)
                }
                .accessibilityIdentifier("defi-hyperliquid-unrealized-pnl")
                #else
                DefiField(.defiValue) {
                    metricValue(position.portfolioValue, isSigned: false)
                } detail: {
                    testnetLabel(position)
                }
                .accessibilityIdentifier("defi-hyperliquid-portfolio-value")

                DefiField(.defiHyperliquidUnrealizedPnl) {
                    metricValue(position.unrealizedPnl, isSigned: true)
                }
                .accessibilityIdentifier("defi-hyperliquid-unrealized-pnl")
                #endif
            }
        }
    }
}

private extension HyperliquidPositionView {
    @ViewBuilder
    func testnetLabel(_ position: HyperliquidPosition) -> some View {
        if position.network == .testnet {
            Text(.defiHyperliquidTestnet)
        }
    }

    func metricValue(_ metric: HyperliquidPosition.Metric, isSigned: Bool) -> some View {
        HStack(spacing: 4) {
            Text(verbatim: Self.text(metric, isSigned: isSigned))
                .style(Self.valueSize, foreground: Self.color(metric, isSigned: isSigned))

            if let help = Self.help(metric, unpricedCoins: position?.unpricedCoins ?? []) {
                Image(systemName: "exclamationmark.circle")
                    .style(Self.valueSize, foreground: .secondary)
                    .help(help)
                    .accessibilityLabel(Text(verbatim: help))
            }
        }
    }

    #if os(iOS)
    static let valueSize = StyledView.Size.calloutHeader
    #else
    static let valueSize = StyledView.Size.mediumHeader
    #endif

    static func color(_ metric: HyperliquidPosition.Metric, isSigned: Bool) -> Color {
        guard isSigned, metric.state == .complete, let usd = metric.usd, usd != 0 else {
            return .primary
        }

        return usd > 0 ? .positive : .negative
    }

    static func help(_ metric: HyperliquidPosition.Metric, unpricedCoins: [String]) -> String? {
        switch metric.state {
        case .complete:
            nil
        case .lowerBound:
            unpricedCoins.isEmpty
                ? nil
                : String(localized: .defiUnpricedTokens(unpricedCoins.formatted(.list(type: .and))))
        case .partial:
            String(localized: .defiHyperliquidPartial)
        case .unavailable:
            String(localized: .defiHyperliquidUnavailable)
        }
    }

    /// "1.2 K US$", "+/−" for PnL, "—" when unknown.
    static func text(_ metric: HyperliquidPosition.Metric, isSigned: Bool) -> String {
        guard let usd = metric.usd, metric.state != .unavailable else {
            return "—"
        }

        let sign = isSigned && usd > 0 ? "+" : ""
        return "\(sign)\(usd.formattedAbbreviated()) US$"
    }
}

extension HyperliquidPlugin {
    func view(_ position: DefiPosition) -> some View {
        HyperliquidPositionView(position: position)
    }
}
