#if os(macOS)
import SwiftUI
import WalletKit

/// Regular-width transactions table. iPad shows one fixed column set; Mac follows the chain's `schema`.
struct TransactionsTable: View {
    let rows: [TransactionRowModel]
    let schema: TransactionTableSchema
    var onRowAppear: (TransactionRowModel.ID) -> Void = { _ in }

    @State private var selection: TransactionRowModel.ID?

    var body: some View {
        Table(rows, selection: $selection) {
            TableColumn("") { model in
                TransactionStatusIcon(model: model, size: Self.statusIconSize)
                    .frame(maxWidth: .infinity)
                    .background(alignment: .topLeading) {
                        TransactionAccessibilityData(model: model)
                    }
            }
            .width(Self.statusColumnWidth)

            TableColumn(.transactionsTableDate) { model in
                Text(verbatim: model.timestamp.map(Self.dateText) ?? "—")
                    .style(Self.textSize, foreground: .secondary)
                    .help(model.timestamp?.formatted(date: .complete, time: .standard) ?? "")
                    .onAppear { onRowAppear(model.id) }
            }
            .width(min: 90, ideal: 126)

            TableColumn(schema.methodTitle) { model in
                Text(verbatim: model.method ?? model.title)
                    .style(Self.textSize, foreground: .primary)
                    .help(model.method ?? model.title)
            }
            .width(min: 80, ideal: 124)

            #if os(macOS)
            macColumns
            #else
            TableColumn(.transactionsTableCounterparty) { model in
                Text(verbatim: model.subtitle)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .style(.callout, foreground: .primary)
                    .help(model.subtitle)
            }
            .width(min: 120, ideal: 198)

            TableColumn(schema.hashTitle) { model in
                Text(verbatim: model.identifier)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .style(.mono, foreground: .secondary)
                    .help(model.identifier)
            }
            .width(min: 100, ideal: 140)
            #endif

            TableColumn(schema.amountTitle) { model in
                TransactionAmountText(model: model, size: Self.textSize)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .help(model.rawAmountText ?? model.amountText)
            }
            .width(min: 90, ideal: 140)

            TableColumn(schema.feeTitle ?? "") { model in
                Text(verbatim: model.feeText)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .style(Self.textSize, foreground: Self.feeColor)
                    .help(model.fee == nil ? "" : "\(model.feeText) \(model.feeSymbol)")
            }
            .width(min: 60, ideal: 92)
            .defaultVisibility(schema.feeTitle == nil ? .hidden : .automatic)
        }
    }
}

#if os(macOS)
private extension TransactionsTable {
    static let feeColor = Color.secondary
    static let monoSize = StyledView.Size.mono
    static let statusColumnWidth: CGFloat = 22
    static let statusIconSize: CGFloat = 12
    static let textSize = StyledView.Size.medium

    static func dateText(_ date: Date) -> String {
        date.formatted(
            Date.VerbatimFormatStyle(
                format: """
                \(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \
                \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)
                """,
                timeZone: .current,
                calendar: .current
            )
        )
    }

    @TableColumnBuilder<TransactionRowModel, Never>
    var macColumns: some TableColumnContent<TransactionRowModel, Never> {
        TableColumn(schema.hashTitle) { model in
            Text(verbatim: model.identifier)
                .lineLimit(1)
                .truncationMode(.middle)
                .style(Self.monoSize, foreground: .secondary)
                .help(model.identifier)
        }
        .width(min: 90, ideal: 150)

        TableColumn(schema.blockTitle ?? "") { model in
            Text(verbatim: model.blockHeight.map(String.init) ?? "—")
                .style(Self.textSize, foreground: .primary)
                .help(model.blockLabel)
        }
        .width(min: 60, ideal: 80)
        .defaultVisibility(schema.blockTitle == nil ? .hidden : .automatic)

        TableColumn(schema.fromTitle ?? "") { model in
            Text(verbatim: model.fromLabel ?? "—")
                .lineLimit(1)
                .truncationMode(.middle)
                .style(Self.textSize, foreground: .primary)
                .help(model.sender ?? model.fromLabel ?? "")
        }
        .width(min: 80, ideal: 130)
        .defaultVisibility(schema.fromTitle == nil ? .hidden : .automatic)

        TableColumn("") { model in
            Text(verbatim: model.direction.rawValue)
                .frame(maxWidth: .infinity)
                .style(Self.textSize, foreground: model.direction.color)
        }
        .width(40)
        .defaultVisibility(schema.showsDirection ? .automatic : .hidden)

        TableColumn(schema.toTitle ?? "") { model in
            Text(verbatim: model.toLabel ?? "—")
                .lineLimit(1)
                .truncationMode(.middle)
                .style(Self.textSize, foreground: .primary)
                .help(model.recipient ?? model.toLabel ?? "")
        }
        .width(min: 80, ideal: 140)
        .defaultVisibility(schema.toTitle == nil ? .hidden : .automatic)
    }
}

private extension TransactionDirection {
    var color: Color {
        switch self {
        case .incoming:
            .positive
        case .outgoing:
            .negative
        case .none, .selfTransfer:
            .secondary
        }
    }
}
#else
private extension TransactionsTable {
    static let feeColor = Color.secondary.opacity(0.6)
    static let monoSize = StyledView.Size.mono
    static let statusColumnWidth: CGFloat = 32
    static let statusIconSize: CGFloat = 16
    static let textSize = StyledView.Size.callout

    static func dateText(_ date: Date) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)

        guard !Calendar.current.isDateInToday(date) else {
            return "Today, \(time)"
        }

        return "\(date.formatted(.dateTime.month(.abbreviated).day())), \(time)"
    }
}
#endif
#endif
