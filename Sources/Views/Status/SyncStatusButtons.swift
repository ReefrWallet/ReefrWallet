//
//  SyncStatusButtons.swift
//  Reefr Wallet
//
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import RequestPool
import SwiftUI

/// Shows the state of one account and opens its details. Observes only that account's channel.
struct AccountStatusButton: View {
    let account: Account

    @State private var isPresented = false
    @State private var isRefreshing = false
    @State private var model: StatusModel?

    var body: some View {
        let state = model.map { SyncStatus($0.status).state } ?? .pending

        Button {
            isPresented = true
        } label: {
            SyncStateLabel(state: state)
        }
        .tint(state.color)
        .help(Text(state.title))
        .accessibilityIdentifier("account-status-button")
        .popover(isPresented: $isPresented) {
            if let model {
                AccountStatusDetails(
                    accountId: account.id,
                    model: model,
                    isRefreshing: isRefreshing,
                    onRefresh: refresh
                )
            }
        }
        .task(id: account.id) {
            model = StatusModel(RequestChannel.account(account))
        }
    }

    private func refresh() {
        isRefreshing = true

        Task {
            await AccountRefresh.run([account])
            isRefreshing = false
        }
    }
}

/// Shows the state of every account and of prices, and opens the details.
struct AppStatusButton: View {
    let onRefresh: () async -> Void

    @State private var isPresented = false
    @State private var isRefreshing = false
    @State private var model: StatusModel?

    var body: some View {
        let state = model.map { AppSyncStatus($0.status).state } ?? .pending

        Button {
            isPresented = true
        } label: {
            SyncStateLabel(state: state)
        }
        .tint(state.color)
        .help(Text(state.title))
        .accessibilityIdentifier("sidebar-status-button")
        // On the Mac it opens over the content, since the sidebar is at the edge of the window.
        .popover(isPresented: $isPresented, arrowEdge: isIOS ? nil : .trailing) {
            if let model {
                AppStatusDetails(isRefreshing: isRefreshing, model: model, onRefresh: refresh)
            }
        }
        .task {
            model = StatusModel(RequestPool.shared)
        }
    }

    private func refresh() {
        isRefreshing = true

        Task {
            await onRefresh()
            isRefreshing = false
        }
    }
}

/// The iPhone toolbar ignores the label's own color, so the buttons also set it as their tint.
private struct SyncStateLabel: View {
    let state: SyncState

    var body: some View {
        Label(state.title, systemImage: state.systemImage)
            .style(foreground: state.color)
    }
}
