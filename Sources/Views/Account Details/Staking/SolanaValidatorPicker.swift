//
//  SolanaValidatorPicker.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 06.11.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import SwiftUI
import WalletKit

/// Picks the validator a stake goes to (ADR-054): a searchable list, best first.
/// Delinquent validators aren't offered.
struct SolanaValidatorPicker: View {
    let validators: [SolanaValidator]

    @Binding var selection: SolanaValidator?

    @State private var draft: SolanaValidator?
    @State private var searchText = ""

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        TransactionSheet(
            title: String(localized: .solanaStakingSelectValidator),
            confirmTitle: String(localized: .commonDone),
            isConfirmEnabled: draft != nil,
            search: isIOS ? nil : TransactionSheetSearch(
                prompt: String(localized: .accountDetailsSearch),
                text: $searchText,
                accessibilityId: "validators-search-field"
            ),
            scrollsContent: isIOS,
            note: isIOS ? nil : String(localized: .solanaStakingNoteValidators),
            onCancel: onCancel,
            onConfirm: onDone,
            accessibilityIds: .init(confirm: "validators-done-button", title: "validators-sheet-title")
        ) {
            ParameterSection(footer: isIOS ? String(localized: .solanaStakingNoteValidators) : nil) {
                #if os(iOS)
                TextField(String(localized: .accountDetailsSearch), text: $searchText)
                    .accessibilityIdentifier("validators-search-field")
                #endif

                if visible.isEmpty {
                    Text(.solanaStakingNoValidators)
                        .style(.medium, foreground: .secondary)
                } else {
                    list
                }
            }
        } fees: {
            EmptyView()
        }
        .onAppear {
            draft = selection
        }
    }
}

// MARK: - Rows

private extension SolanaValidatorPicker {
    @ViewBuilder
    var list: some View {
        #if os(macOS)
        StakingValidatorTable(rows: visible.map(Self.tableRow), selection: selectedId) { row in
            logo(validators.first { $0.id == row.id })
        }
        #else
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                ForEach(visible) { validator in
                    row(validator)
                }
            }
        }
        .frame(minHeight: 280)
        #endif
    }

    func row(_ validator: SolanaValidator) -> some View {
        let isSelected = draft?.id == validator.id

        return StakingPickerRow(isSelected: isSelected) {
            draft = validator
        } content: {
            logo(validator)

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: validator.name ?? validator.voteAddress)
                    .style(isIOS ? .large : .medium, foreground: .primary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if let commission = validator.commission {
                    Text(.solanaStakingCommission(
                        (Double(commission) / 100).formatted(.percent.precision(.fractionLength(0...2)))
                    ))
                        .style(.small, foreground: .secondary)
                }
            }

            Spacer()

            if let apy = validator.apy {
                Text(.solanaStakingApy(
                    (apy / 100.0).formatted(.percent.precision(.fractionLength(0...2)))
                ))
                    .style(.medium, foreground: .primary)
            }
        }
        .accessibilityIdentifier("validator-\(validator.id)")
    }

    func logo(_ validator: SolanaValidator?) -> some View {
        let size: CGFloat = isIOS ? 28 : 18

        return AsyncImage(url: validator?.imageURL) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            Text(verbatim: String((validator?.name ?? "?").prefix(1)).uppercased())
                .style(.small, foreground: .secondary)
        }
        .frame(width: size, height: size)
        .background(Color.secondary.opacity(0.12))
        .clipShape(Circle())
    }
}

// MARK: - Logic

private extension SolanaValidatorPicker {
    func onCancel() {
        dismiss()
    }

    func onDone() {
        selection = draft
        dismiss()
    }

    #if os(macOS)
    var selectedId: Binding<String?> {
        Binding {
            draft?.id
        } set: { id in
            draft = validators.first { $0.id == id }
        }
    }

    static func tableRow(_ validator: SolanaValidator) -> StakingValidatorTableRow {
        StakingValidatorTableRow(
            id: validator.id,
            name: validator.name ?? validator.voteAddress,
            apy: validator.apy.map { $0 / 100 },
            commission: validator.commission.map { Decimal($0) / 100 }
        )
    }
    #endif

    var visible: [SolanaValidator] {
        let votable = validators.filter { !$0.isDelinquent }
        let query = searchText.trimmingCharacters(in: .whitespaces)

        guard !query.isEmpty else {
            return votable
        }

        return votable.filter {
            ($0.name ?? "").localizedCaseInsensitiveContains(query)
                || $0.voteAddress.localizedCaseInsensitiveContains(query)
        }
    }
}

#Preview {
    @Previewable @State var selection: SolanaValidator? = SolanaValidator(
        voteAddress: "PreviewVote3".padding(toLength: 44, withPad: "x", startingAt: 0)
    )

    let validators = (1...30).map { index in
        SolanaValidator(
            apy: Decimal(480 + index * 5) / 100,
            commission: 0,
            name: index.isMultiple(of: 4) ? nil : "Validator \(index)",
            voteAddress: "PreviewVote\(index)".padding(toLength: 44, withPad: "x", startingAt: 0)
        )
    }

    SolanaValidatorPicker(validators: validators, selection: $selection)
}
