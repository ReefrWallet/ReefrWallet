//
//  SectionAnimation.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 06.12.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import SwiftUI

/// Runs `body` animated on iOS, where lists animate inserted and removed sections, and plainly on Mac.
func withSectionAnimation(_ body: () -> Void) {
    #if os(iOS)
    withAnimation(.default, body)
    #else
    body()
    #endif
}
