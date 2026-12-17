//
//  SyncStatus.swift
//  Reefr Wallet
//
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import Foundation
import RequestPool

/// The overall state of an account or the app, from what its channels report. See ADR-085.
enum SyncState: Equatable {
    case current
    /// Something failed, and nothing is trying again yet.
    case failed
    /// A server is paused, busy or unreachable, so updates take longer.
    case limited
    /// Nothing has finished since launch.
    case pending
    case updating
}

/// A part of an account or the app that updates on its own, as listed to the user.
enum SyncTopic: CaseIterable, Hashable {
    // In the order shown.
    case balances
    case transactions
    case history
    case staking
    case defi
    case nfts
    case approvals
    case prices
    case tokenDetails

    /// `nil` for activities that aren't shown.
    init?(_ activity: Activity) {
        switch activity {
        case .approvals: self = .approvals
        case .balances, .changedBalances: self = .balances
        case .defi: self = .defi
        case .discovery, .stakingSubmissions, .watching: return nil
        case .history: self = .history
        case .nfts: self = .nfts
        case .prices: self = .prices
        case .staking: self = .staking
        case .tokenDetails: self = .tokenDetails
        case .transactions: self = .transactions
        }
    }
}

/// What one topic is doing and how it last ended.
struct SyncActivity: Equatable, Identifiable {
    struct Failure: Equatable {
        /// The provider asked to wait, so it is tried again later.
        let isBusy: Bool
        let message: String
    }

    let topic: SyncTopic
    let failure: Failure?
    /// Requests answered in the current run.
    let finishedRequests: Int
    let isRunning: Bool
    /// When it last finished since launch. A failure may have followed.
    let updatedAt: Date?

    var id: SyncTopic { topic }
}

extension SyncActivity {
    init?(topic: SyncTopic, activities: [(activity: Activity, status: ActivityStatus)]) {
        guard !activities.isEmpty else {
            return nil
        }

        let balances = activities.first { $0.activity == .balances }?.status

        let failures = activities.compactMap { activity, status -> ActivityFailure? in
            // Refreshing every balance makes up for a failed update of some.
            if activity == .changedBalances, let failure = status.lastFailure, let success = balances?.lastSuccess,
               failure.date <= success {
                return nil
            }

            return status.lastFailure
        }

        let running = activities.filter(\.status.isRunning)
        // Updating some balances doesn't make all of them current.
        let updates = activities.filter { $0.activity != .changedBalances }

        self.topic = topic
        failure = failures.max { $0.date < $1.date }.map {
            Failure(isBusy: $0.error.isProviderBusy, message: $0.error.localizedDescription)
        }

        finishedRequests = running.reduce(0) { $0 + $1.status.finished }
        isRunning = !running.isEmpty
        updatedAt = updates.compactMap(\.status.lastSuccess).min()
    }
}

/// A server that holds requests back.
struct SyncServer: Equatable, Identifiable {
    enum Problem: Equatable {
        /// `nil` if it isn't known when it ends.
        case paused(until: Date?)
        case slowed
        case unavailable
    }

    let host: String
    let problem: Problem

    var id: String { host }

    /// The host in a scope or endpoint name such as `https://example.com REST` or `https://example.com#1a2b`.
    static func host(in name: String) -> String {
        let origin = String(name.prefix { $0 != " " && $0 != "#" })

        // Blockfrost's quotas span its networks.
        guard let host = URL(string: origin)?.host() else {
            return origin.hasPrefix("blockfrost") ? "blockfrost.io" : origin
        }

        return host
    }

    /// One entry per host, with its worst problem.
    static func servers(in status: RequestStatus) -> [SyncServer] {
        var problems: [String: Problem] = [:]

        for endpoint in status.unavailable {
            problems[host(in: endpoint.value)] = .unavailable
        }

        for (scope, limit) in status.limits {
            let host = host(in: scope.value)

            switch (limit, problems[host]) {
            case (.slowed, nil): problems[host] = .slowed
            case let (.paused(date), .paused(other)):
                // An unknown end outlasts a known one.
                problems[host] = .paused(until: date.flatMap { date in other.map { max(date, $0) } })
            case let (.paused(date), _): problems[host] = .paused(until: date)
            case (.slowed, _): break
            }
        }

        return problems.map(SyncServer.init(host:problem:)).sorted { $0.host < $1.host }
    }
}

/// The status of one account, or of the app's own channel for prices.
struct SyncStatus: Equatable {
    let activities: [SyncActivity]
    let servers: [SyncServer]
    let state: SyncState

    init(_ status: RequestStatus) {
        let servers = SyncServer.servers(in: status)
        activities = Self.activities(in: status.activities)
        self.servers = servers
        state = Self.state(of: activities, servers: servers, isQueued: status.queued > 0)
    }

    /// - Parameter servers: Those that may hold `activities` back.
    static func state(of activities: [SyncActivity], servers: [SyncServer], isQueued: Bool) -> SyncState {
        // Checks for new transactions are too short and frequent to show.
        let running = activities.filter { $0.isRunning && $0.topic != .transactions }
        let idle = activities.filter { !running.contains($0) }

        let isHeldBack = servers.contains { server in
            switch server.problem {
            case .paused, .unavailable: isQueued || !running.isEmpty
            // A server stays slowed long after it was busy.
            case .slowed: isQueued && !running.isEmpty
            }
        }

        if idle.contains(where: { $0.failure?.isBusy == false }) {
            return .failed
        }

        if idle.contains(where: { $0.failure != nil }) || isHeldBack {
            return .limited
        }

        if !running.isEmpty {
            return .updating
        }

        return activities.contains { $0.updatedAt != nil } ? .current : .pending
    }

    static func activities(in statuses: [ActivityStatus]) -> [SyncActivity] {
        let topics = Dictionary(grouping: statuses.compactMap { status in
            Activity(name: status.id.activity).map { (activity: $0, status: status) }
        }) { SyncTopic($0.activity) }

        return SyncTopic.allCases.compactMap { SyncActivity(topic: $0, activities: topics[$0] ?? []) }
    }
}

/// The status of every account together with prices.
struct AppSyncStatus: Equatable {
    /// By channel name.
    let accounts: [String: SyncState]
    /// Prices and token details.
    let market: [SyncActivity]
    let servers: [SyncServer]
    let state: SyncState

    init(_ status: RequestStatus) {
        let channels = Dictionary(grouping: status.activities, by: \.id.channel).mapValues(SyncStatus.activities)
        let marketName = RequestChannel.market.name
        let servers = SyncServer.servers(in: status)

        // Which account a server holds back isn't known here.
        accounts = channels
            .filter { $0.key != marketName && !$0.value.isEmpty }
            .mapValues { SyncStatus.state(of: $0, servers: [], isQueued: false) }
        market = channels[marketName] ?? []
        self.servers = servers
        state = SyncStatus.state(of: channels.values.flatMap(\.self), servers: servers, isQueued: status.queued > 0)
    }
}
