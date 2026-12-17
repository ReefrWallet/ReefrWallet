//
//  AppUpdater.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 09.12.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

#if os(macOS)

import Sparkle
import SwiftUI

/// Sparkle's updater (ADR-084). Debug builds don't start it: Xcode replaces them, and update
/// prompts would get in the way of UI tests.
@MainActor @Observable
final class AppUpdater {
    private(set) var canCheckForUpdates = false

    var automaticallyChecksForUpdates: Bool {
        didSet {
            controller.updater.automaticallyChecksForUpdates = automaticallyChecksForUpdates
        }
    }

    @ObservationIgnored private let controller: SPUStandardUpdaterController
    @ObservationIgnored private var observation: NSKeyValueObservation?

    init() {
        #if DEBUG
        let startsUpdater = false
        #else
        let startsUpdater = true
        #endif

        controller = SPUStandardUpdaterController(
            startingUpdater: startsUpdater,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )

        automaticallyChecksForUpdates = controller.updater.automaticallyChecksForUpdates
        observation = controller.updater.observe(
            \.canCheckForUpdates,
            options: [.initial, .new]
        ) { [weak self] updater, _ in
            MainActor.assumeIsolated {
                self?.canCheckForUpdates = updater.canCheckForUpdates
            }
        }
    }

    func checkForUpdates() {
        controller.checkForUpdates(nil)
    }
}

// MARK: - CheckForUpdatesButton

/// "Check for Updates…", disabled while a check is in progress.
struct CheckForUpdatesButton: View {
    let updater: AppUpdater

    var body: some View {
        Button(.appCheckForUpdates) {
            updater.checkForUpdates()
        }
        .disabled(!updater.canCheckForUpdates)
    }
}

#endif
