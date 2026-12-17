//
//  StakingValidatorTable.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 07.12.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

#if os(macOS)
import SwiftUI

/// A Mac validator picker table, sortable by any column. Rows keep their given order, best first, until a header is
/// clicked.
struct StakingValidatorTable<Logo: View>: View {
    let rows: [StakingValidatorTableRow]
    var showsApy = true

    @Binding var selection: StakingValidatorTableRow.ID?

    @ViewBuilder var logo: (StakingValidatorTableRow) -> Logo

    @State private var sortOrder: [KeyPathComparator<StakingValidatorTableRow>] = []

    var body: some View {
        Table(sorted, selection: $selection, sortOrder: $sortOrder) {
            TableColumn(Text(.stakingTableName), value: \.name, comparator: .localizedStandard) { row in
                HStack(spacing: 8) {
                    logo(row)

                    Text(verbatim: row.name)
                        .style(.medium)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .accessibilityIdentifier("validator-\(row.id)")
            }

            TableColumn(Text(.stakingTableCommission), value: \.commissionSortKey) { row in
                Self.percentText(row.commission)
            }
            .width(min: 80, ideal: 90, max: 110)
            .alignment(.numeric)

            if showsApy {
                TableColumn(Text(.stakingTableApy), value: \.apySortKey) { row in
                    Self.percentText(row.apy)
                }
                .width(min: 60, ideal: 70, max: 90)
                .alignment(.numeric)
            }
        }
    }
}

/// A validator as the table shows it. Rates are fractions: 0.05 is 5%.
struct StakingValidatorTableRow: Identifiable {
    let id: String
    let name: String
    var apy: Decimal?
    var commission: Decimal?
}

// MARK: - Sorting

private extension StakingValidatorTable {
    var sorted: [StakingValidatorTableRow] {
        sortOrder.isEmpty ? rows : rows.sorted(using: sortOrder)
    }

    static func percentText(_ value: Decimal?) -> some View {
        Text(verbatim: value?.formatted(.percent.precision(.fractionLength(0 ... 2))) ?? "—")
            .style(.medium)
    }
}

private extension StakingValidatorTableRow {
    /// Unknown rates sort as the worst: no APY lowest, no commission highest.
    var apySortKey: Decimal { apy ?? -1 }
    var commissionSortKey: Decimal { commission ?? 1 }
}
#endif
