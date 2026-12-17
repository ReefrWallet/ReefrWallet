//
//  StakingPickerRow.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 07.12.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import SwiftUI

/// A validator, pool or representative picker row. Mac fills a selected row like a table selection, drawing its
/// content in dark appearance so `.primary` and `.secondary` stay legible on the accent color; iOS shows a checkmark.
struct StakingPickerRow<Content: View>: View {
    let isSelected: Bool
    var isDisabled = false
    let action: () -> Void
    @ViewBuilder let content: Content

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                #if os(macOS)
                content
                    .environment(\.colorScheme, isSelected ? .dark : colorScheme)
                #else
                content

                if isSelected {
                    Image(systemName: "checkmark")
                        .style(foreground: .accentColor)
                }
                #endif
            }
            #if os(macOS)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(isSelected ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 6))
            #endif
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.5 : 1)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
