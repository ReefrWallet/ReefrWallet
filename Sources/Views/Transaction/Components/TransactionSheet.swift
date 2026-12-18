//
//  TransactionSheet.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 21.10.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import SwiftUI

/// The shared send/sign sheet (ADR-042): a parameters section, an optional
/// fees section, then Estimate Fees, Cancel and Next/Confirm. Content scrolls
/// under the title and buttons (ADR-080).
struct TransactionSheet<Parameters: View, Fees: View>: View {
    let title: String
    let confirmTitle: String
    let isConfirmEnabled: Bool
    var isEstimateFeesEnabled = true
    /// Disables Cancel/Confirm while the confirmed operation runs.
    var isProcessing = false
    /// Replaces "Cancel", as an outcome's Close does; `isCancelHidden` removes the button.
    var cancelTitle: String?
    var isCancelHidden = false
    /// Replaces "Estimate Fees", as an outcome's explorer link does.
    var estimateTitle: String?
    /// `nil` hides the Estimate Fees button.
    var onEstimateFees: (() -> Void)?
    /// Adds items, e.g. Add Recipient: a section after the parameters on iOS, buttons after Estimate Fees on Mac.
    var secondaryActions: [TransactionSheetAction] = []
    /// A search field pinned under the Mac title, so a long list scrolls beneath it.
    var search: TransactionSheetSearch?
    /// `false` fills the Mac sheet with content that scrolls itself, such as a table, which then passes under the
    /// title and buttons.
    var scrollsContent = true
    /// A note above the Mac buttons, for a sheet whose content doesn't scroll.
    var note: String?
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var accessibilityIds = AccessibilityIds()

    @ViewBuilder let parameters: Parameters
    @ViewBuilder let fees: Fees

    #if os(macOS)
    @State private var buttonsHeight: CGFloat = 0
    @State private var contentHeight: CGFloat = 0
    @State private var headerHeight: CGFloat = 0
    #endif

    var body: some View {
        #if os(macOS)
        content
            .sheetBar(edge: .top) {
                header
                    .padding(.horizontal, 20)
                    .padding(.top, 20)
                    .padding(.bottom, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }
            }
            .sheetBar(edge: .bottom) {
                buttons
                    .padding(.horizontal, 20)
                    .padding(.top, 16)
                    .padding(.bottom, 20)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { buttonsHeight = $0 }
            }
            .textFieldStyle(.roundedBorder)
            .frame(
                width: 530,
                height: scrollsContent
                    ? min(headerHeight + contentHeight + buttonsHeight, Self.maxHeight)
                    : Self.maxHeight
            )
        #else
        NavigationStack {
            Form {
                parameters

                if !secondaryActions.isEmpty {
                    Section {
                        ForEach(secondaryActions, id: \.accessibilityId) { secondaryAction in
                            Button(secondaryAction.title, action: secondaryAction.action)
                                .frame(maxWidth: .infinity)
                                .disabled(!secondaryAction.isEnabled || isProcessing)
                                .accessibilityIdentifier(secondaryAction.accessibilityId)
                        }
                    }
                }

                fees

                if let onEstimateFees {
                    Section {
                        Button(estimateText, action: onEstimateFees)
                            .frame(maxWidth: .infinity)
                            .disabled(!isEstimateFeesEnabled)
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(verbatim: title)
                        .style(.headline)
                        .accessibilityIdentifier(accessibilityIds.title)
                }

                if !isCancelHidden {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(cancelText, action: onCancel)
                            .disabled(isProcessing)
                            .accessibilityIdentifier(accessibilityIds.cancel)
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button(confirmTitle, action: onConfirm)
                        .disabled(!isConfirmEnabled || isProcessing)
                        .accessibilityIdentifier(accessibilityIds.confirm)
                }
            }
        }
        #endif
    }
}

/// A search field in the sheet's header.
struct TransactionSheetSearch {
    let prompt: String
    let text: Binding<String>
    var accessibilityId = "transaction-search-field"
}

/// A sheet button beside the standard ones, e.g. Add Recipient. `accessibilityId` identifies it among others.
struct TransactionSheetAction {
    let title: String
    var isEnabled = true
    var accessibilityId = "transaction-secondary-button"
    let action: () -> Void
}

extension TransactionSheet {
    struct AccessibilityIds {
        var cancel = "transaction-cancel-button"
        var confirm = "transaction-confirm-button"
        var title = "transaction-sheet-title"
    }

    private var cancelText: String {
        cancelTitle ?? String(localized: .commonCancel)
    }

    private var estimateText: String {
        estimateTitle ?? String(localized: .transactionEstimateFees)
    }
}

// MARK: - Subviews

#if os(macOS)
private extension TransactionSheet {
    /// Taller content scrolls between the title and buttons.
    static var maxHeight: CGFloat { 640 }

    var buttons: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let note {
                Text(verbatim: note)
                    .style(.small, foreground: .secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            buttonsRow
        }
    }

    var buttonsRow: some View {
        HStack {
            if let onEstimateFees {
                Button(estimateText, action: onEstimateFees)
                    .disabled(!isEstimateFeesEnabled)
            }

            ForEach(secondaryActions, id: \.accessibilityId) { secondaryAction in
                Button(secondaryAction.title, action: secondaryAction.action)
                    .disabled(!secondaryAction.isEnabled || isProcessing)
                    .accessibilityIdentifier(secondaryAction.accessibilityId)
            }

            Spacer()

            if !isCancelHidden {
                Button(cancelText, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                    .disabled(isProcessing)
                    .accessibilityIdentifier(accessibilityIds.cancel)
            }

            // Prominent, not `.defaultAction`: Return in a field must not send.
            Button(confirmTitle, action: onConfirm)
                .buttonStyle(.borderedProminent)
                .disabled(!isConfirmEnabled || isProcessing)
                .accessibilityIdentifier(accessibilityIds.confirm)
        }
    }

    @ViewBuilder
    var content: some View {
        let stack = VStack(alignment: .leading, spacing: 16) {
            parameters
            fees
        }
        .padding(.horizontal, 20)

        if scrollsContent {
            ScrollView {
                stack
                    .padding(.bottom, 20)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
        } else {
            stack
        }
    }

    var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: title)
                .style(.largeHeader)
                .accessibilityIdentifier(accessibilityIds.title)

            if let search {
                TextField(search.prompt, text: search.text)
                    .accessibilityIdentifier(search.accessibilityId)
            }
        }
    }
}
#endif
