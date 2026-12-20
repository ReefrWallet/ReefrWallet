import Foundation
import os
import RequestPool
import SwiftData
import WalletKit

/// Keeps account-relevant token prices fresh. Prices all due tokens, oldest price first, in batched
/// requests so rate-limited public sources stay within quota (ADR-047).
actor TokenPriceScheduler {
    static let batchSize = 100
    /// Retry delay for a token whose last fetch failed, so unpriceable tokens don't drain quotas.
    static let failureRetryInterval: TimeInterval = 10 * 60
    static let idleDelay = Duration.seconds(15)
    /// How long a token waits for its sources to recover when they don't say: doubles from the first to the second.
    static let deferralDelays: ClosedRange<TimeInterval> = 30 ... 10 * 60
    /// A paused server is skipped for now rather than waited for, so it can't hold up other chains.
    static let pauseLimit = Duration.seconds(5)
    static let refreshInterval: TimeInterval = 5 * 60
    static let tokenSpacing = Duration.seconds(1)

    private struct Deferral {
        let delay: TimeInterval
        let until: Date
    }

    private let databaseService: DatabaseService
    /// Tokens none of whose sources can answer now. They stay due, but leave the batch to others until then.
    private var deferrals: [PersistentIdentifier: Deferral] = [:]
    private let priceService: TokenPriceService
    /// Refresh intervals of sources whose remaining quota doesn't allow the usual one, and when they were worked out.
    private var sourceIntervals: (date: Date, values: [String: TimeInterval])?
    private var sleepTask: Task<Void, Never>?
    private var task: Task<Void, Never>?

    init(databaseService: DatabaseService? = nil, priceService: TokenPriceService? = nil) {
        self.databaseService = databaseService ?? DI.injectOrFail(DatabaseService.self)
        self.priceService = priceService ?? DI.injectOrFail(TokenPriceService.self)
    }

    /// Ends the current idle wait so due tokens are fetched now. Never shortens a deferral.
    func refreshNow() {
        sleepTask?.cancel()
    }

    func start() {
        guard task == nil else {
            return
        }

        Logger.prices.debug("Starting periodic token price updates")

        task = Task(priority: .utility) { [weak self] in
            await self?.run()
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        sleepTask?.cancel()
    }

    /// Prices one batch of due tokens and returns how long to wait before the next batch.
    func updateDueTokens(now: Date = .now) async -> Duration {
        let requests: [TokenPriceRequest]

        do {
            requests = try await databaseService.fetchTokensDueForPriceUpdate(
                now: now,
                refreshInterval: Self.refreshInterval,
                failureRetryInterval: Self.failureRetryInterval,
                limit: Self.batchSize,
                sourceIntervals: currentSourceIntervals(now: now),
                excluding: Set(deferrals.filter { now < $0.value.until }.keys)
            )
        } catch {
            Logger.prices.error("Cannot fetch tokens due for price update: \(String(describing: error), privacy: .public)")
            return Self.idleDelay
        }

        guard !requests.isEmpty else {
            return Self.idleDelay
        }

        Logger.prices.trace("Price update: \(requests.count, privacy: .public) tokens due")

        let results = await resolvedPrices(requests, now: now)

        var updatedTokens: [Token] = []

        for (request, result) in zip(requests, results) {
            let id = request.tokenId

            switch result {
            case let .success(price):
                id.map { deferrals[$0] = nil }
                var token = request.token
                token.coinGeckoId = price.coinGeckoId ?? token.coinGeckoId
                token.priceSourceId = price.sourceId
                token.usdPrice = price.usdPrice
                updatedTokens.append(token)
                Logger.prices.trace("\(request.description, privacy: .public): \(price.usdPrice, privacy: .public) USD from \(price.sourceId, privacy: .public)")
            case let .failure(error):
                // A provider outage says nothing about the token: leave it due.
                guard !error.isProviderWide else {
                    id.map { postpone($0, after: error, now: now) }
                    continue
                }

                id.map { deferrals[$0] = nil }
                Logger.prices.trace("\(request.description, privacy: .public): no price: \(String(describing: error), privacy: .public)")
                await markFailed(request)
            }
        }

        do {
            try await databaseService.updateTokenPrices(updatedTokens)
        } catch {
            Logger.prices.error("Cannot save token prices: \(String(describing: error), privacy: .public)")
        }

        // A full batch suggests more tokens are due.
        return requests.count < Self.batchSize ? Self.idleDelay : Self.tokenSpacing
    }
}

private extension TokenPriceScheduler {
    /// Counts as failed, for the status shown to the user, if no source answered at all.
    func resolvedPrices(_ requests: [TokenPriceRequest], now: Date) async -> [Result<ResolvedTokenPrice, any Error>] {
        var results: [Result<ResolvedTokenPrice, any Error>] = []

        try? await RequestChannel.market.run(.prices, pauseLimit: Self.pauseLimit) {
            results = await priceService.resolvedPrices(requests, now: now)

            let errors = results.compactMap { result -> (any Error)? in
                if case let .failure(error) = result, error.isProviderWide {
                    error
                } else {
                    nil
                }
            }

            if let error = errors.first, errors.count == results.count {
                throw error
            }
        }

        return results
    }

    func postpone(_ token: PersistentIdentifier, after error: any Error, now: Date) {
        let delays = Self.deferralDelays
        let delay = deferrals[token].map { min($0.delay * 2, delays.upperBound) } ?? delays.lowerBound
        // Asking a paused server again costs nothing, and by then the user may have set another key or node.
        let latest = now.addingTimeInterval(delays.upperBound)
        let until = min(error.quotaResumesAt ?? now.addingTimeInterval(delay), latest)
        deferrals[token] = Deferral(delay: delay, until: until)
        Logger.prices.trace("Price sources rate-limited or failing, asking again at \(until, privacy: .public)")
    }

    func currentSourceIntervals(now: Date) async -> [String: TimeInterval] {
        if let sourceIntervals, now.timeIntervalSince(sourceIntervals.date) < Self.refreshInterval {
            return sourceIntervals.values
        }

        do {
            let tokens = try await databaseService.fetchTokensDueForPriceUpdate(
                now: now,
                refreshInterval: 0,
                failureRetryInterval: 0,
                limit: .max
            )

            let values = await priceService.sourceIntervals(for: tokens, minimum: Self.refreshInterval, now: now)
            sourceIntervals = (now, values)
            return values
        } catch {
            return [:]
        }
    }

    func run() async {
        while !Task.isCancelled {
            let delay = await updateDueTokens()

            guard delay > .zero else {
                continue
            }

            let sleeper = Task {
                _ = try? await Task.sleep(for: delay)
            }

            sleepTask = sleeper
            await sleeper.value
            sleepTask = nil
        }
    }

    /// Stamps failures too, so a token that always fails can't hold up the rest of the queue.
    func markFailed(_ request: TokenPriceRequest) async {
        do {
            try await databaseService.markTokenPriceFetchFailed(request.token, at: .now)
        } catch {
            Logger.prices.error("Cannot mark \(request.description, privacy: .public) price fetch failed: \(String(describing: error), privacy: .public)")
        }
    }
}

private extension TokenPriceRequest {
    var description: String {
        "\(token.symbol) [\(token.blockchain.map { "\($0)" } ?? "?")]"
    }
}
