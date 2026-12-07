//
//  SheetBar.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 06.12.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import SwiftUI

extension View {
    /// A sheet's title or button bar that scrolling content passes under, with the soft scroll edge effect on OS 26.
    @ViewBuilder
    func sheetBar(edge: VerticalEdge, @ViewBuilder content: () -> some View) -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            safeAreaBar(edge: edge, spacing: 0, content: content)
                .scrollEdgeEffectStyle(.soft, for: edge == .top ? .top : .bottom)
        } else {
            safeAreaInset(edge: edge, spacing: 0) {
                content()
                    .background(isIOS ? Color.discoverySurface : Color.discoveryBackground)
            }
        }
    }
}
