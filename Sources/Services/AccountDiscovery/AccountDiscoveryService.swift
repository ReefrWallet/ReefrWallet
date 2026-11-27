//
//  AccountDiscoveryService.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 26.11.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import Foundation
import WalletKit

/// Finds the used accounts of a restored or connected key on every
/// supported mainnet (ADR-074).
///
/// Account-based series stop after ``gapLimit`` unused addresses in a row;
/// Bitcoin and Cardano stop at the first unused account (BIP-44). Scans are
/// bounded by ``indexCap``/``accountCap``, ``maxConcurrentSeries`` and
/// ``deadline``. Cancelling the consuming task cancels every request.
struct AccountDiscoveryService: Sendable {
    static let accountCap = 20
    /// The backend discovered Bitcoin accounts use, as Add Account defaults to.
    static let bitcoinBackend = BitcoinBackendKind.electrum
    static let deadline = Duration.seconds(180)
    static let gapLimit = 20
    static let indexCap = 100
    static let maxConcurrentSeries = 6
    static let window = 20

    let checker: any AccountActivityChecking
    var deadline = Self.deadline

    /// The window a source prepares and a scan reads at a time.
    static func window(of series: DiscoverySeries) -> Int {
        series.stopsAtFirstUnused ? 5 : window
    }

    /// The most indices a scan of `series` reads.
    static func cap(of series: DiscoverySeries) -> Int {
        series.stopsAtFirstUnused ? accountCap : indexCap
    }

    /// Scans `series`, reporting every change. Series past ``deadline`` end
    /// as ``SeriesProgress/notFinished``.
    func discover(_ series: [DiscoverySeries], source: any DiscoveryAddressSource) -> AsyncStream<SeriesUpdate> {
        AsyncStream { continuation in
            let task = Task {
                await run(series, source: source) { continuation.yield($0) }
                continuation.finish()
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private func run(
        _ series: [DiscoverySeries],
        source: any DiscoveryAddressSource,
        report: @escaping @Sendable (SeriesUpdate) -> Void
    ) async {
        let finished = FinishedSeries()

        @Sendable func scanReporting(_ item: DiscoverySeries) async -> ScanChild {
            await RequestLane.$current.withValue(.interactive) {
                await scan(item, source: source) { update in
                    if update.progress.isFinal {
                        finished.insert(update.series)
                    }

                    report(update)
                }
            }

            return .scanned
        }

        for item in series {
            report(SeriesUpdate(found: [], progress: .waiting, series: item))
        }

        Logger.verbose("Discovery: \(series.count) series, deadline \(deadline)")
        let clock = ContinuousClock()
        let start = clock.now

        do {
            try await RequestLane.$current.withValue(.interactive) {
                try await source.prepare(series) { Self.window(of: $0) }
            }

            Logger.verbose("Discovery: source prepared in \(clock.now - start)")
        } catch {
            Logger.warning("Discovery: preparing the source failed: \(error)")

            for item in series {
                report(SeriesUpdate(found: [], progress: .failed(error.localizedDescription), series: item))
            }

            return
        }

        await runScans(series, deadline: deadline, scan: scanReporting)

        for item in series where !finished.contains(item) {
            Logger.warning("Discovery: \(item.id) not finished")
            report(SeriesUpdate(found: [], progress: .notFinished, series: item))
        }

        Logger.verbose("Discovery: done in \(clock.now - start)")
    }

    /// Runs `scan` for each series, at most ``maxConcurrentSeries`` at a
    /// time, until all finish or `deadline` passes.
    private func runScans(
        _ series: [DiscoverySeries],
        deadline: Duration,
        scan: @escaping @Sendable (DiscoverySeries) async -> ScanChild
    ) async {
        await withTaskGroup(of: ScanChild.self) { group in
            group.addTask {
                try? await Task.sleep(for: deadline)
                return .deadline
            }

            var pending = series[...]
            var running = 0

            while running < Self.maxConcurrentSeries, let item = pending.popFirst() {
                running += 1
                group.addTask { await scan(item) }
            }

            while running > 0, let child = await group.next() {
                guard child == .scanned else {
                    Logger.warning("Discovery: deadline passed with \(running) series running, \(pending.count) queued")
                    break
                }

                running -= 1

                if let item = pending.popFirst() {
                    running += 1
                    group.addTask { await scan(item) }
                }
            }

            group.cancelAll()
        }
    }

    /// Scans one series, reporting progress, and finally its outcome.
    func scan(
        _ series: DiscoverySeries,
        source: any DiscoveryAddressSource,
        report: (SeriesUpdate) -> Void
    ) async {
        if let reason = checker.unavailability(of: series.blockchain) {
            Logger.verbose("Discovery: \(series.id) skipped: \(reason)")
            report(SeriesUpdate(found: [], progress: .skipped(reason), series: series))
            return
        }

        var found: [DiscoveredAccount] = []
        var isPartial = false
        var unusedRun = 0
        var index = 0
        let cap = Self.cap(of: series)
        let clock = ContinuousClock()
        let start = clock.now

        // Checking a window can take a while: show the series as started.
        report(SeriesUpdate(found: found, progress: .scanning(checked: 0), series: series))

        do {
            scanning: while index < cap {
                let indices = index..<min(index + Self.window(of: series), cap)
                let candidates = try await source.candidates(of: series, indices: indices)

                let evidence = try await logged("\(series.id) checks \(indices)") {
                    try await checker.evidence(candidates.map(\.address), on: series.blockchain)
                }

                try Task.checkCancellation()

                for (candidate, evidence) in zip(candidates, evidence) {
                    index = candidate.index + 1

                    switch evidence {
                    case .inconclusive:
                        isPartial = true
                    case .unused:
                        unusedRun += 1
                    case .used:
                        found.append(DiscoveredAccount(series: series, candidate: candidate))
                        unusedRun = 0
                    }

                    if series.stopsAtFirstUnused ? evidence == .unused : unusedRun >= Self.gapLimit {
                        break scanning
                    }
                }

                report(SeriesUpdate(found: found, progress: .scanning(checked: index), series: series))

                guard !candidates.isEmpty else {
                    break
                }
            }

            Logger.verbose("Discovery: \(series.id) completed in \(clock.now - start), \(found.count) found")
            report(SeriesUpdate(found: found, progress: .completed(partial: isPartial), series: series))
        } catch {
            // Cancelled requests surface as transport errors too.
            let isCancelled = error is CancellationError || Task.isCancelled
            Logger.warning("Discovery: \(series.id) stopped at \(index) after \(clock.now - start): \(error)")
            let progress = isCancelled ? SeriesProgress.notFinished : .failed(error.localizedDescription)
            report(SeriesUpdate(found: found, progress: progress, series: series))
        }
    }
}

private enum ScanChild {
    case deadline
    case scanned
}

/// The series that reached a final state, shared across scan tasks.
private final class FinishedSeries: @unchecked Sendable {
    private let lock = NSLock()
    private var series: Set<DiscoverySeries> = []

    var count: Int {
        lock.withLock { series.count }
    }

    func contains(_ item: DiscoverySeries) -> Bool {
        lock.withLock { series.contains(item) }
    }

    func insert(_ item: DiscoverySeries) {
        lock.withLock { _ = series.insert(item) }
    }
}
