//
//  UniswapV3PositionView.swift
//  Reefr Wallet
//
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import BigInt
import SwiftUI
import WalletKit

/// One Uniswap V3 LP position as a DeFi widget.
struct UniswapV3PositionView: View {
    let row: UniswapV3Row?

    init(position: DefiPosition) {
        row = UniswapV3Row(position)
    }

    var body: some View {
        if let row {
            DefiWidget {
                #if os(iOS)
                phoneRows(row)
                #else
                macColumns(row)
                #endif
            }
            .accessibilityIdentifier("defi-uniswap-row-\(row.position.tokenId)")
        }
    }
}

private extension UniswapV3PositionView {
    #if os(iOS)
    @ViewBuilder
    func phoneRows(_ row: UniswapV3Row) -> some View {
        DefiRow(.defiPool) {
            pairLabel(row)
                .style(.calloutHeader, foreground: .primary)
            rangeLabel(row, bounds: row.rangeText)

            HStack(spacing: 4) {
                PositionStatusText(status: row.position.status)
                if row.isRevertCollateral {
                    Text(verbatim: "·")
                    custodianLabel(row)
                }
            }
            .style(.calloutHeader)
        }

        DefiRow(.defiPosition) {
            Text(verbatim: row.pooledText)
                .style(.calloutHeader, foreground: .primary)
            valueLabel(row)
        }

        DefiRow(.defiUniswapV3Fees) {
            HStack(spacing: 4) {
                feesLabel(row)
                    .style(.calloutHeader, foreground: .primary)
                Text(verbatim: "·")
                Text(.defiFieldTitle(String(localized: .defiUniswapV3Apr)))
                aprLabel(row)
                    .style(.calloutHeader, foreground: .primary)
            }

            if row.feesUSDText == nil {
                Text(verbatim: row.feeAmountsText)
            }
        }
    }
    #else
    @ViewBuilder
    func macColumns(_ row: UniswapV3Row) -> some View {
        DefiField {
            HStack(spacing: 4) {
                pairLabel(row)
                Text(verbatim: "·")
                    .foregroundStyle(.secondary)
                PositionStatusText(status: row.position.status)
            }
        } detail: {
            rangeLabel(row, bounds: row.rangeBounds)
        }

        DefiField {
            Text(verbatim: row.pooledText)
        } detail: {
            valueLabel(row)
        }

        DefiField(.defiUniswapV3Fees) {
            feesLabel(row)
        } detail: {
            Text(verbatim: row.feeAmountsText)
        }

        DefiField(.defiUniswapV3Apr) {
            aprLabel(row)
        } detail: {
            custodianLabel(row)
                .style(.caption)
                .fontWeight(.semibold)
        }
    }
    #endif

    /// "Revert collateral" when a protocol holds the NFT.
    @ViewBuilder
    func custodianLabel(_ row: UniswapV3Row) -> some View {
        if let custodian = row.position.custodian, row.isRevertCollateral {
            Text(.defiUniswapV3RevertCollateral)
                .foregroundStyle(Color.caution)
                .help(String(localized: .defiUniswapV3CustodianHelp(custodian.vault)))
        }
    }

    /// "WETH / USDC"; fee tier and creation date in its help.
    func pairLabel(_ row: UniswapV3Row) -> some View {
        let created = row.createdText.map { String(localized: .defiUniswapV3CreatedOn($0)) }

        return Text(verbatim: row.pairName)
            .help([row.feeTier, created].compactMap(\.self).joined(separator: " · "))
    }

    @ViewBuilder
    func rangeLabel(_ row: UniswapV3Row, bounds: String) -> some View {
        if row.isFullRange {
            Text(.defiUniswapV3FullRange)
        } else {
            Text(verbatim: bounds)
        }
    }

    func valueLabel(_ row: UniswapV3Row) -> some View {
        Text(verbatim: row.valueText)
            .help(row.unpricedSymbols.map { String(localized: .defiUnpricedTokens($0)) } ?? "")
    }

    /// Fees in USD, "—" when unpriced; lifetime and claimable amounts in its help.
    func feesLabel(_ row: UniswapV3Row) -> some View {
        let help = [
            row.lifetimeFeesText.map { String(localized: .defiUniswapV3LifetimeFees($0)) },
            row.claimableText.map {
                "\(String(localized: .defiUniswapV3Claimable($0))) \(String(localized: .defiUniswapV3ClaimableHelp))"
            }
        ]

        return Text(verbatim: row.feesUSDText ?? "—")
            .help(help.compactMap(\.self).joined(separator: "\n"))
    }

    func aprLabel(_ row: UniswapV3Row) -> some View {
        historyLabel(row, text: row.aprText)
            .help(String(localized: .defiUniswapV3AprHelp))
    }

    @ViewBuilder
    func historyLabel(_ row: UniswapV3Row, text: String?) -> some View {
        if let text {
            Text(verbatim: text)
        } else if row.position.historyState == .loading {
            ProgressView()
                .controlSize(.mini)
                .help(String(localized: .defiUniswapV3LoadingHistory))
        } else {
            let help = row.position.historyState == .unavailable
                ? String(localized: .defiUniswapV3HistoryUnavailable)
                : ""

            Text(verbatim: "—")
                .help(help)
        }
    }
}

#if DEBUG
extension DefiPosition {
    /// A WETH/USDC position for previews.
    static func uniswapPreview(
        id: String,
        tick: Int = 0,
        liquidity: Int = 1,
        history: UniswapV3Position.HistoryState = .complete,
        isPriced: Bool = true,
        ticks: (lower: Int, upper: Int) = (-199_200, -191_100),
        custodian: UniswapV3Position.Custodian? = nil
    ) -> DefiPosition {
        let weth = UniswapV3Position.Token(
            address: "0x1", decimals: 18, imageURL: nil, priceAt: .now, symbol: "WETH", usdPrice: isPriced ? 3_000 : nil
        )

        let usdc = UniswapV3Position.Token(
            address: "0x2",
            decimals: 6,
            imageURL: nil,
            priceAt: .now,
            symbol: "USDC",
            usdPrice: 1
        )

        let current = ticks.lower + tick * (ticks.upper - ticks.lower) / 2 + (ticks.upper - ticks.lower) / 2
        let position = UniswapV3Position(
            apr: history == .complete ? 0.306 : nil,
            chainId: 1,
            createdAt: history == .complete ? .now.addingTimeInterval(-90 * 86_400) : nil,
            custodian: custodian,
            deployed: .init(BigUInt(5) * BigUInt(10).power(17), 39_000_000),
            deployedUSD: 1_539,
            fee: 500,
            fees: .init(BigUInt(3) * BigUInt(10).power(15), 10_440_000),
            feesUSD: 19.44,
            history: .empty,
            historyState: history,
            isFeesExact: true,
            lifetimeFees: nil,
            liquidity: String(liquidity),
            pendingFees: .zero,
            pinned: BlockRef(hash: "0x0", number: 1, timestamp: .now),
            priceCurrent: UniswapV3Math.price(atTick: current, decimals0: 18, decimals1: 6),
            priceLower: UniswapV3Math.price(atTick: ticks.lower, decimals0: 18, decimals1: 6),
            priceUpper: UniswapV3Math.price(atTick: ticks.upper, decimals0: 18, decimals1: 6),
            tickCurrent: current,
            tickLower: ticks.lower,
            tickUpper: ticks.upper,
            token0: weth,
            token1: usdc,
            tokenId: id,
            tokensOwed: liquidity == 0 ? .init(BigUInt(10).power(17), 0) : .zero,
            valueUSD: isPriced ? 1_598.47 : nil
        )

        return DefiPosition(
            id: id,
            key: "1:\(id)",
            kind: .uniswapV3,
            payload: (try? position.encoded()) ?? Data(),
            updatedAt: .now,
            usdValue: isPriced ? 1_598.47 : 39
        )
    }
}

#Preview("Uniswap V3") {
    let positions: [DefiPosition] = [
        .uniswapPreview(id: "1"),
        .uniswapPreview(id: "2", tick: 2),
        .uniswapPreview(id: "3", liquidity: 0),
        .uniswapPreview(id: "4", history: .loading),
        .uniswapPreview(id: "5", isPriced: false),
        .uniswapPreview(id: "6", ticks: (-887_270, 887_270)),
        .uniswapPreview(id: "7", custodian: .init(kind: .revertLend, vault: "0x74e6afef5705beb1"))
    ]

    #if os(iOS)
    List {
        Section {
            ForEach(positions) { UniswapV3PositionView(position: $0).listRowSeparator(.hidden) }
        } header: {
            Text(.defiUniswapV3Title)
        }
    }
    .listStyle(.plain)
    #else
    Table(of: DefiPosition.self) {
        TableColumn(.defiUniswapV3Title) { UniswapV3PositionView(position: $0) }
    } rows: {
        Section(.defiUniswapV3Title) {
            ForEach(positions) { TableRow($0) }
        }
    }
    .tableColumnHeaders(.hidden)
    .alternatingRowBackgrounds(.disabled)
    .frame(width: 1_100, height: 640)
    #endif
}
#endif

extension UniswapV3Plugin {
    func view(_ position: DefiPosition) -> some View {
        UniswapV3PositionView(position: position)
    }
}
