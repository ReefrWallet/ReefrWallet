//
//  SyncStatusDetails.swift
//  Reefr Wallet
//
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import RequestPool
import SwiftData
import SwiftUI

/// What an account is updating, when each part was last updated and why it failed.
struct AccountStatusDetails: View {
    let isRefreshing: Bool
    let model: StatusModel
    let onRefresh: () -> Void

    @Query private var accounts: [AccountModel]

    init(
        accountId: PersistentIdentifier?,
        model: StatusModel,
        isRefreshing: Bool,
        onRefresh: @escaping () -> Void
    ) {
        self.isRefreshing = isRefreshing
        self.model = model
        self.onRefresh = onRefresh

        if let accountId {
            _accounts = Query(filter: #Predicate { $0.persistentModelID == accountId })
        } else {
            _accounts = Query(filter: .false)
        }
    }

    var body: some View {
        let status = SyncStatus(model.status)
        // Outlasts a relaunch, unlike the channel's date.
        let balancesUpdatedAt = accounts.first?.balancesUpdatedAt

        StatusDetailsLayout(state: status.state, isRefreshing: isRefreshing, onRefresh: onRefresh) { now in
            if !status.activities.isEmpty {
                StatusSection(title: nil) {
                    ForEach(status.activities) { activity in
                        ActivityRow(
                            activity: activity,
                            now: now,
                            updatedAt: activity.topic == .balances ? balancesUpdatedAt : activity.updatedAt
                        )
                    }
                }
            }

            ServersSection(now: now, servers: status.servers)
        }
    }
}

/// The accounts that aren't up to date, prices, and the servers that hold requests back.
struct AppStatusDetails: View {
    let isRefreshing: Bool
    let model: StatusModel
    let onRefresh: () -> Void

    @Query(sort: \AccountModel.name) private var accounts: [AccountModel]

    var body: some View {
        let status = AppSyncStatus(model.status)

        let shown = accounts.compactMap { account -> (account: AccountModel, state: SyncState)? in
            switch status.accounts[RequestChannel.name(of: account.id)] {
            case nil, .current, .pending: nil
            case let state?: (account, state)
            }
        }

        StatusDetailsLayout(state: status.state, isRefreshing: isRefreshing, onRefresh: onRefresh) { now in
            if !shown.isEmpty {
                StatusSection(title: .statusAccounts) {
                    ForEach(shown, id: \.account.id) { account, state in
                        AccountRow(name: account.name, state: state)
                    }
                }
            }

            if !status.market.isEmpty {
                StatusSection(title: .statusMarket) {
                    ForEach(status.market) { activity in
                        ActivityRow(activity: activity, now: now, updatedAt: activity.updatedAt)
                    }
                }
            }

            ServersSection(now: now, servers: status.servers)
        }
    }
}

// MARK: - Rows

private struct AccountRow: View {
    let name: String
    let state: SyncState

    var body: some View {
        HStack {
            Text(verbatim: name)
                .style(isPhone ? .body : .medium)
                .lineLimit(1)

            Spacer()

            Label(state.title, systemImage: state.systemImage)
                .style(isPhone ? .caption : .small, foreground: state.color ?? .secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ActivityRow: View {
    let activity: SyncActivity
    let now: Date
    let updatedAt: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(activity.topic.title)
                    .style(isPhone ? .body : .medium)

                Spacer()

                if activity.showsProgress {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            Text(detail)
                .style(isPhone ? .caption : .small, foreground: .secondary)

            if let failure = activity.failure {
                Text(failure.isBusy ? String(localized: .statusBusy) : failure.message)
                    .style(isPhone ? .caption : .small, foreground: failure.isBusy ? .caution : .negative)
                    .lineLimit(3)
                    .help(failure.message)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var detail: LocalizedStringResource {
        if activity.showsProgress {
            activity.finishedRequests > 0 ? .statusRequestsFinished(activity.finishedRequests) : .statusUpdating
        } else if let updatedAt {
            .statusUpdated(min(updatedAt, now).relative(to: now))
        } else {
            .statusPending
        }
    }
}

private struct ServersSection: View {
    let now: Date
    let servers: [SyncServer]

    var body: some View {
        if !servers.isEmpty {
            StatusSection(title: .statusServers) {
                ForEach(servers) { server in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: server.host)
                            .style(isPhone ? .body : .medium)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        Text(server.problem.title(at: now))
                            .style(isPhone ? .caption : .small, foreground: .secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

// MARK: - Layout

private struct StatusDetailsLayout<Content: View>: View {
    let state: SyncState
    let isRefreshing: Bool
    let onRefresh: () -> Void
    /// Given the current time, so that dates stay right while the status doesn't change.
    @ViewBuilder let content: (Date) -> Content

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { context in
            #if os(iOS)
            List {
                content(context.date)

                Section {
                    refreshButton
                }
            }
            .phoneSheet(state.title, cancelTitle: .commonDone, onCancel: { dismiss() })
            .presentationDetents([.medium, .large])
            .frame(minWidth: 320, minHeight: 400)
            #else
            VStack(alignment: .leading, spacing: 12) {
                Label(state.title, systemImage: state.systemImage)
                    .style(.mediumHeader, foreground: state.color ?? .primary)

                ViewThatFits(in: .vertical) {
                    sections(at: context.date)

                    ScrollView {
                        sections(at: context.date)
                    }
                }

                refreshButton
            }
            .padding()
            .frame(width: 300, alignment: .leading)
            .frame(maxHeight: 520, alignment: .top)
            #endif
        }
    }

    private var refreshButton: some View {
        Button(.statusRefresh, systemImage: "arrow.clockwise", action: onRefresh)
            .disabled(isRefreshing)
            .accessibilityIdentifier("status-refresh-button")
    }

    #if os(macOS)
    private func sections(at date: Date) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            content(date)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    #endif
}

private struct StatusSection<Content: View>: View {
    let title: LocalizedStringResource?
    @ViewBuilder let content: Content

    var body: some View {
        #if os(iOS)
        Section {
            content
        } header: {
            if let title {
                Text(title)
            }
        }
        #else
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Divider()

                Text(title)
                    .style(.smallHeader, foreground: .secondary)
            }

            content
        }
        #endif
    }
}
