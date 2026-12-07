//
//  SuiValidatorPicker.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 08.11.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import SwiftUI
import WalletKit

/// Picks the validator a stake goes to (ADR-060): a searchable list by name, with each one's
/// commission. There is no APY: Sui has no source for it.
struct SuiValidatorPicker: View {
    let validators: [SuiValidator]

    @Binding var selection: SuiValidator?

    @State private var draft: SuiValidator?
    @State private var searchText = ""

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        TransactionSheet(
            title: String(localized: .suiStakingSelectValidator),
            confirmTitle: String(localized: .commonDone),
            isConfirmEnabled: draft != nil,
            search: isIOS ? nil : TransactionSheetSearch(
                prompt: String(localized: .accountDetailsSearch),
                text: $searchText,
                accessibilityId: "validators-search-field"
            ),
            scrollsContent: isIOS,
            note: isIOS ? nil : String(localized: .suiStakingNoteValidators),
            onCancel: onCancel,
            onConfirm: onDone,
            accessibilityIds: .init(confirm: "validators-done-button", title: "validators-sheet-title")
        ) {
            ParameterSection(footer: isIOS ? String(localized: .suiStakingNoteValidators) : nil) {
                #if os(iOS)
                TextField(String(localized: .accountDetailsSearch), text: $searchText)
                    .accessibilityIdentifier("validators-search-field")
                #endif

                if visible.isEmpty {
                    Text(.suiStakingNoValidators)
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

private extension SuiValidatorPicker {
    @ViewBuilder
    var list: some View {
        #if os(macOS)
        StakingValidatorTable(
            rows: visible.map(Self.tableRow),
            showsApy: false,
            selection: selectedId
        ) { _ in
            EmptyView()
        }
        #else
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                ForEach(visible, id: \.address) { validator in
                    row(validator)
                }
            }
        }
        .frame(minHeight: 280)
        #endif
    }

    func row(_ validator: SuiValidator) -> some View {
        let isSelected = draft?.address == validator.address

        return StakingPickerRow(isSelected: isSelected) {
            draft = validator
        } content: {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: validator.name)
                    .style(isIOS ? .large : .medium, foreground: .primary)

                Text(.suiStakingCommission(Self.commissionText(validator)))
                    .style(.small, foreground: .secondary)
            }

            Spacer()
        }
        .accessibilityIdentifier("validator-\(validator.address)")
    }
}

// MARK: - Logic

extension SuiValidatorPicker {
    /// `5%`: the commission is reported in basis points.
    static func commissionText(_ validator: SuiValidator) -> String {
        (Decimal(validator.commissionBasisPoints) / 10_000).formatted(.percent.precision(.fractionLength(0...2)))
    }
}

private extension SuiValidatorPicker {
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
            draft?.address
        } set: { address in
            draft = validators.first { $0.address == address }
        }
    }

    static func tableRow(_ validator: SuiValidator) -> StakingValidatorTableRow {
        StakingValidatorTableRow(
            id: validator.address,
            name: validator.name,
            commission: Decimal(validator.commissionBasisPoints) / 10_000
        )
    }
    #endif

    var visible: [SuiValidator] {
        let query = searchText.trimmingCharacters(in: .whitespaces)

        guard !query.isEmpty else {
            return validators
        }

        return validators.filter {
            $0.name.localizedCaseInsensitiveContains(query) || $0.address.localizedCaseInsensitiveContains(query)
        }
    }
}
