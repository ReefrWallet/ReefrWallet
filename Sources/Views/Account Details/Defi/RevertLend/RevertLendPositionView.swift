//
//  RevertLendPositionView.swift
//  Reefr Wallet
//
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import BigInt
import SwiftUI
import WalletKit

/// A Revert Lend loan or deposit as a DeFi widget. See ADR-077.
struct RevertLendPositionView: View {
    let position: RevertLendPosition?

    init(position: DefiPosition) {
        self.position = try? position.payload.decoded()
    }

    var body: some View {
        switch position {
        case let .deposit(deposit):
            depositWidget(deposit)
        case let .loan(loan):
            loanWidget(loan)
        case nil:
            EmptyView()
        }
    }
}

// MARK: - Loan

private extension RevertLendPositionView {
    func loanWidget(_ loan: RevertLendPosition.Loan) -> some View {
        DefiWidget {
            #if os(iOS)
            DefiRow(.defiPool) {
                pairLabel(loan)
                    .style(.calloutHeader, foreground: .primary)
            }

            DefiRow(.defiRevertLendHealth) {
                LoanHealthText(loan: loan)
                    .style(.calloutHeader)
            }

            DefiRow(.defiRevertLendDebt) {
                Text(verbatim: debtText(loan))
                    .style(.calloutHeader, foreground: .primary)
            }

            DefiRow(.defiRevertLendBorrowApr) {
                Text(verbatim: loan.borrowAPR.map(Self.percent) ?? "—")
                    .style(.calloutHeader, foreground: .primary)
            }
            #else
            DefiField(.defiPool) {
                pairLabel(loan)
            }

            DefiField(.defiRevertLendHealth) {
                LoanHealthText(loan: loan)
            }

            DefiField(.defiRevertLendDebt) {
                Text(verbatim: debtText(loan))
            }

            DefiField(.defiRevertLendBorrowApr) {
                Text(verbatim: loan.borrowAPR.map(Self.percent) ?? "—")
            }
            #endif
        }
        .accessibilityIdentifier("defi-revert-loan-\(loan.tokenId)")
    }

    /// "WETH / USDC"; fee tier and position number in its help.
    func pairLabel(_ loan: RevertLendPosition.Loan) -> some View {
        Text(verbatim: UniswapV3Row.pairName(loan.token0, loan.token1))
            .help(
                "\(UniswapV3Row.feeTier(loan.fee)) · \(String(localized: .defiRevertLendPosition(loan.tokenId)))"
            )
    }

    func debtText(_ loan: RevertLendPosition.Loan) -> String {
        UniswapV3Row.usd(loan.asset.usdValue(loan.debtAmount) ?? loan.asset.decimalAmount(loan.debtAmount))
    }
}

// MARK: - Deposit

private extension RevertLendPositionView {
    func depositWidget(_ deposit: RevertLendPosition.Deposit) -> some View {
        let amount = deposit.asset.decimalAmount(deposit.amountValue).formatted(symbol: deposit.asset.symbol)
        let value = UniswapV3Row.usd(deposit.asset.usdValue(deposit.amountValue) ?? 0)
        let apr = deposit.supplyAPR.map(Self.percent) ?? "—"

        return DefiWidget {
            #if os(iOS)
            DefiRow(.defiRevertLendDeposit) {
                Text(verbatim: amount)
                    .style(.calloutHeader, foreground: .primary)
            }

            DefiRow(.defiValue) {
                Text(verbatim: value)
                    .style(.calloutHeader, foreground: .primary)
            }

            DefiRow(.defiRevertLendSupplyApr) {
                Text(verbatim: apr)
                    .style(.calloutHeader, foreground: .primary)
            }
            #else
            DefiField(.defiRevertLendDeposit) {
                Text(verbatim: amount)
            }

            DefiField(.defiValue) {
                Text(verbatim: value)
            }

            DefiField(.defiRevertLendSupplyApr) {
                Text(verbatim: apr)
            }
            #endif
        }
        .accessibilityIdentifier("defi-revert-deposit")
    }
}

// MARK: - Shared

private extension RevertLendPositionView {
    static func percent(_ value: Decimal) -> String {
        value.formatted(.percent.precision(.fractionLength(2)))
    }
}

/// "5.38 · Healthy", colored: at risk below 1.2, liquidatable below 1; "No debt" without debt.
struct LoanHealthText: View {
    static let riskThreshold: Decimal = 1.2

    let loan: RevertLendPosition.Loan

    var body: some View {
        Text(verbatim: text)
            .foregroundStyle(color)
            .help(String(localized: .defiRevertLendHealthHelp(collateral)))
    }

    private var collateral: String {
        UniswapV3Row.usd(loan.asset.decimalAmount(loan.collateralValueAmount))
    }

    private var color: Color {
        guard let health = loan.health else {
            return .secondary
        }

        if health < 1 {
            return .negative
        }

        return health < Self.riskThreshold ? .caution : .positive
    }

    private var text: String {
        guard let health = loan.health else {
            return String(localized: .defiRevertLendNoDebt)
        }

        let status: LocalizedStringResource = if health < 1 {
            .defiRevertLendLiquidatable
        } else if health < Self.riskThreshold {
            .defiRevertLendAtRisk
        } else {
            .defiRevertLendHealthy
        }

        return "\(health.formatted(.number.precision(.fractionLength(2)))) · \(String(localized: status))"
    }
}

#if DEBUG
extension DefiPosition {
    /// A WETH/USDC loan with `debt` US$ against 1,600 US$ of collateral, for previews.
    static func revertLoanPreview(id: String, debt: Decimal) -> DefiPosition {
        let usdc = UniswapV3Position.Token(
            address: "0x2",
            decimals: 6,
            imageURL: nil,
            priceAt: .now,
            symbol: "USDC",
            usdPrice: 1
        )

        let weth = UniswapV3Position.Token(
            address: "0x1",
            decimals: 18,
            imageURL: nil,
            priceAt: .now,
            symbol: "WETH",
            usdPrice: 3_000
        )

        let units = { (usd: Decimal) in String(describing: NSDecimalNumber(decimal: usd * 1_000_000).intValue) }
        let loan = RevertLendPosition.Loan(
            asset: usdc,
            borrowAPR: 0.082,
            chainId: 42_161,
            collateralValue: units(1_200),
            debt: units(debt),
            fee: 500,
            fullValue: units(1_600),
            liquidationCost: "0",
            token0: weth,
            token1: usdc,
            tokenId: id,
            vault: "0x74e6afef5705beb126c6d3bf46f8fad8f3e07825"
        )

        let position = RevertLendPosition.loan(loan)

        return DefiPosition(
            id: id,
            key: position.key,
            kind: .revertLend,
            payload: (try? position.encoded()) ?? Data(),
            updatedAt: .now,
            usdValue: position.usdValue
        )
    }

    static let revertDepositPreview: DefiPosition = {
        let usdc = UniswapV3Position.Token(
            address: "0x2",
            decimals: 6,
            imageURL: nil,
            priceAt: .now,
            symbol: "USDC",
            usdPrice: 1
        )

        let position = RevertLendPosition.deposit(
            .init(amount: "2500000000", asset: usdc, supplyAPR: 0.061, vault: "0x74e6")
        )

        return DefiPosition(
            id: "deposit",
            key: position.key,
            kind: .revertLend,
            payload: (try? position.encoded()) ?? Data(),
            updatedAt: .now,
            usdValue: position.usdValue
        )
    }()
}

#Preview("Revert Lend") {
    let positions: [DefiPosition] = [
        .revertLoanPreview(id: "1", debt: 500),
        .revertLoanPreview(id: "2", debt: 1_100),
        .revertLoanPreview(id: "3", debt: 1_300),
        .revertLoanPreview(id: "4", debt: 0),
        .revertDepositPreview
    ]

    #if os(iOS)
    List {
        Section {
            ForEach(positions) { RevertLendPositionView(position: $0).listRowSeparator(.hidden) }
        } header: {
            Text(.defiRevertLendTitle)
        }
    }
    .listStyle(.plain)
    #else
    ScrollView {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(positions) { RevertLendPositionView(position: $0) }
        }
        .padding()
    }
    .frame(width: 1_100, height: 460)
    #endif
}
#endif

extension RevertLendPlugin {
    func view(_ position: DefiPosition) -> some View {
        RevertLendPositionView(position: position)
    }
}
