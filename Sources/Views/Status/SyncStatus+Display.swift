//
//  SyncStatus+Display.swift
//  Reefr Wallet
//
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import SwiftUI

extension SyncActivity {
    /// Checks for new transactions are too short and frequent to show.
    var showsProgress: Bool {
        isRunning && topic != .transactions
    }
}

extension SyncServer.Problem {
    func title(at now: Date) -> LocalizedStringResource {
        switch self {
        case let .paused(date?) where date > now: .statusServerPausedUntil(date.relative(to: now))
        case .paused: .statusServerPaused
        case .slowed: .statusServerSlowed
        case .unavailable: .statusServerUnavailable
        }
    }
}

extension SyncState {
    var color: Color? {
        switch self {
        case .current, .pending, .updating: nil
        case .failed: .negative
        case .limited: .caution
        }
    }

    var systemImage: String {
        switch self {
        case .current: "checkmark.circle"
        case .failed: "exclamationmark.triangle"
        case .limited: "hourglass"
        case .pending: "circle.dashed"
        case .updating: "arrow.triangle.2.circlepath"
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .current: .statusCurrent
        case .failed: .statusFailed
        case .limited: .statusLimited
        case .pending: .statusPending
        case .updating: .statusUpdating
        }
    }
}

extension SyncTopic {
    var title: LocalizedStringResource {
        switch self {
        case .approvals: .accountDetailsApprovals
        case .balances: .accountDetailsBalances
        case .defi: .accountDetailsDefi
        case .history: .statusHistory
        case .nfts: .accountDetailsNfts
        case .prices: .statusPrices
        case .staking: .accountDetailsStaking
        case .tokenDetails: .statusTokenDetails
        case .transactions: .statusNewTransactions
        }
    }
}

extension Date {
    /// Such as "5 minutes ago", for use in a sentence.
    func relative(to now: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.dateTimeStyle = .named
        formatter.formattingContext = .middleOfSentence
        return formatter.localizedString(for: self, relativeTo: now)
    }
}
