//
//  DefiWidget.swift
//  Reefr Wallet
//
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import SwiftUI

/// One DeFi record as a bordered card: equal columns of `DefiField`s on Mac, `DefiRow`s on iPhone.
struct DefiWidget<Content: View>: View {
    let columns: Int
    let content: Content

    /// `columns` applies on Mac only.
    init(columns: Int = 4, @ViewBuilder content: () -> Content) {
        self.columns = columns
        self.content = content()
    }

    var body: some View {
        Group {
            #if os(iOS)
            VStack(alignment: .leading, spacing: 10) {
                content
            }
            #else
            EqualColumns(count: columns, spacing: 16) {
                content
            }
            #endif
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
    }
}

/// Mac widget column: "Title: **value**" over a secondary detail line.
struct DefiField<Value: View, Detail: View>: View {
    let detail: Detail
    let title: LocalizedStringResource?
    let value: Value

    init(
        _ title: LocalizedStringResource? = nil,
        @ViewBuilder value: () -> Value,
        @ViewBuilder detail: () -> Detail = { EmptyView() }
    ) {
        self.detail = detail()
        self.title = title
        self.value = value()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                if let title {
                    Text(.defiFieldTitle(String(localized: title)))
                        .style(.medium, foreground: .secondary)
                        .layoutPriority(1)
                }

                value
                    .style(.mediumHeader, foreground: .primary)
            }

            detail
                .style(.caption, foreground: .secondary)
        }

        // Truncates with "…" rather than shrinking; the title stays whole.
        .lineLimit(1)
    }
}

/// iPhone widget row: a label on the left, values stacked on the right.
struct DefiRow<Values: View>: View {
    let title: LocalizedStringResource
    let values: Values

    init(_ title: LocalizedStringResource, @ViewBuilder values: () -> Values) {
        self.title = title
        self.values = values()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .style(.callout, foreground: .secondary)

            Spacer(minLength: 12)

            VStack(alignment: .trailing, spacing: 2) {
                values
            }
            .style(.callout, foreground: .secondary)
            .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Columns of equal width; fewer subviews leave the trailing columns empty.
struct EqualColumns: Layout {
    let count: Int
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? subviews.reduce(0) { $0 + $1.sizeThatFits(.unspecified).width }
        let column = columnWidth(width)
        let height = subviews.map { $0.sizeThatFits(ProposedViewSize(width: column, height: nil)).height }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let column = columnWidth(bounds.width)

        for (index, subview) in subviews.prefix(count).enumerated() {
            subview.place(
                at: CGPoint(x: bounds.minX + CGFloat(index) * (column + spacing), y: bounds.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: column, height: nil)
            )
        }
    }

    private func columnWidth(_ width: CGFloat) -> CGFloat {
        max((width - spacing * CGFloat(count - 1)) / CGFloat(count), 0)
    }
}

/// "In range", "Out of range" or "Withdrawn", colored.
struct PositionStatusText: View {
    let status: UniswapV3Position.Status

    var body: some View {
        Text(title)
            .foregroundStyle(color)
    }

    private var color: Color {
        switch status {
        case .inRange: .positive
        case .outOfRange: .caution
        case .withdrawn: .secondary
        }
    }

    private var title: LocalizedStringResource {
        switch status {
        case .inRange: .defiUniswapV3InRange
        case .outOfRange: .defiUniswapV3OutOfRange
        case .withdrawn: .defiUniswapV3Withdrawn
        }
    }
}
