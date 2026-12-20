import Foundation
import os
import SwiftData
import WalletKit

/// Fetches and persists token USD prices through an ordered source registry.
final class TokenPriceService: @unchecked Sendable {
    private let databaseService: DatabaseService?
    private let routes: PriceRoutes

    /// - Parameters:
    ///   - sources: Universal sources tried for every token, in order; no per-chain routing.
    ///   - routes: Per-chain and universal sources; takes precedence over `sources`.
    init(
        databaseService: DatabaseService? = nil,
        sources: [any PriceSource]? = nil,
        routes: PriceRoutes? = nil
    ) {
        if let routes {
            self.databaseService = databaseService
            self.routes = routes
        } else if let sources {
            self.databaseService = databaseService
            self.routes = PriceRoutes(chains: [:], universal: sources)
        } else {
            self.databaseService = databaseService ?? DI.injectOrFail(DatabaseService.self)
            self.routes = .live(clientProvider: DI.injectOrFail(BlockchainClientProvider.self))
        }
    }

    func usdPrice(_ token: Token, rpcURL: URL) async throws -> Decimal {
        let price = try await resolvedPrice(token, rpcURL: rpcURL)

        guard let coinGeckoId = price.coinGeckoId,
              token.coinGeckoId != coinGeckoId,
              let databaseService else {
            return price.usdPrice
        }

        var updatedToken = token
        updatedToken.coinGeckoId = coinGeckoId
        updatedToken.priceSourceId = price.sourceId
        updatedToken.usdPrice = price.usdPrice
        try await databaseService.updateTokenPrices([updatedToken])
        return price.usdPrice
    }

    /// Tries the token's chain sources, then the universal ones, except that its last successful source goes first.
    func resolvedPrice(_ token: Token, rpcURL: URL) async throws -> ResolvedTokenPrice {
        try await resolvedPrices([TokenPriceRequest(rpcURL: rpcURL, token: token)])[0].get()
    }

    /// Like ``resolvedPrice(_:rpcURL:)`` for many tokens at once. Chains are priced concurrently, and tokens that
    /// reach CoinGecko together in a few requests; results align with `requests`. Each source's outcome is recorded
    /// per token, and a source that couldn't serve a token is skipped for a week (`now` dates both).
    func resolvedPrices(
        _ requests: [TokenPriceRequest],
        now: Date = .now
    ) async -> [Result<ResolvedTokenPrice, any Swift.Error>] {
        let statuses = await statuses(for: requests)
        var first: [Candidates] = []
        // Tokens waiting for CoinGecko, with the sources to try if it has no price.
        var last: [Candidates] = []
        var passes: [Blockchain?: Pass] = [:]

        for (index, request) in requests.enumerated() {
            let ordered = orderedSources(for: request.token, statuses: statuses[index], now: now)
            let coinGeckoIndex = ordered.firstIndex { $0 is CoinGeckoPriceSource }
            let sources = Array(ordered[..<(coinGeckoIndex ?? ordered.endIndex)])
            first.append(Candidates(index: index, request: request, sources: sources))

            if let coinGeckoIndex {
                let sources = Array(ordered[(coinGeckoIndex + 1)...])
                last.append(Candidates(index: index, request: request, sources: sources))
            }
        }

        await price(first, in: &passes)
        last.removeAll { passes[$0.request.token.blockchain]?.prices[$0.index] != nil }

        if let coinGecko, !last.isEmpty {
            await price(last, from: coinGecko, in: &passes)
            last.removeAll { passes[$0.request.token.blockchain]?.prices[$0.index] != nil }
            await price(last, in: &passes)
        }

        await save(passes.values.flatMap(\.outcomes), at: now)

        return requests.enumerated().map { index, request in
            let pass = passes[request.token.blockchain]
            return pass?.prices[index].map { .success($0) }
                ?? .failure(pass?.errors[index] ?? WalletKitError.unsupportedFeature)
        }
    }

    /// Refresh intervals, by source id, of the sources whose remaining quota doesn't allow `minimum` for `requests`,
    /// all the tokens kept up to date.
    func sourceIntervals(
        for requests: [TokenPriceRequest],
        minimum: TimeInterval,
        now: Date
    ) async -> [String: TimeInterval] {
        guard let coinGecko, let usage = await coinGecko.usage() else {
            return [:]
        }

        // Tokens without a price yet may need it too.
        let tokens = requests.map(\.token).filter { [nil, coinGecko.id].contains($0.priceSourceId) }
        let interval = CoinGeckoPriceSource.refreshInterval(
            calls: coinGecko.requestCount(for: tokens),
            remaining: usage.credits - usage.used,
            renewal: usage.renewsAt,
            now: now
        )

        return interval > minimum ? [coinGecko.id: interval] : [:]
    }
}

private extension TokenPriceService {
    /// Sources still to try for one token.
    struct Candidates {
        /// The token's place among the requests.
        let index: Int
        let request: TokenPriceRequest
        let sources: [any PriceSource]
    }

    /// What was learned about one chain's tokens, by index.
    struct Pass {
        /// The most telling error per request: provider-wide failures, the one ending first if known, then other
        /// transient errors, then misses.
        var errors: [Int: any Swift.Error] = [:]
        /// Failures of whole sources by id. Other tokens of the chain get them without another request.
        var halted: [String: any Swift.Error] = [:]
        var outcomes: [TokenSourceResult] = []
        var prices: [Int: ResolvedTokenPrice] = [:]

        mutating func fail(_ error: any Swift.Error, source: any PriceSource, candidates: Candidates) {
            record(TokenSourceOutcome(error: error), source: source, request: candidates.request)

            if error.isProviderWide {
                halted[source.id] = error
            }

            guard let known = errors[candidates.index] else {
                errors[candidates.index] = error
                return
            }

            let (rank, knownRank) = (Self.rank(error), Self.rank(known))
            let endsFirst = error.quotaResumesAt ?? .now < known.quotaResumesAt ?? .now

            if rank > knownRank || rank == knownRank && (!error.isProviderWide || endsFirst) {
                errors[candidates.index] = error
            }
        }

        mutating func record(_ outcome: TokenSourceOutcome, source: any PriceSource, request: TokenPriceRequest) {
            outcomes.append(TokenSourceResult(outcome: outcome, sourceId: source.id, token: request.token))
        }

        private static func rank(_ error: any Swift.Error) -> Int {
            if error.isProviderWide {
                3
            } else if error.isSourceUnavailable || error is NoQuote {
                1
            } else {
                2
            }
        }
    }

    var coinGecko: CoinGeckoPriceSource? {
        routes.universal.lazy.compactMap { $0 as? CoinGeckoPriceSource }.first
    }

    func orderedSources(for token: Token, statuses: [TokenSourceStatus], now: Date) -> [any PriceSource] {
        let sources = routes.sources(for: token.blockchain).filter { source in
            !statuses.contains { $0.sourceId == source.id && $0.isSkipped(at: now) }
        }

        return sources.filter { $0.id == token.priceSourceId } + sources.filter { $0.id != token.priceSourceId }
    }

    /// Prices every chain's tokens from their own sources, chains side by side and a chain's tokens in turn.
    func price(_ candidates: [Candidates], in passes: inout [Blockchain?: Pass]) async {
        let chains = Dictionary(grouping: candidates) { $0.request.token.blockchain }

        await withTaskGroup(of: (Blockchain?, Pass).self) { group in
            for (blockchain, candidates) in chains {
                let pass = passes[blockchain] ?? Pass()

                group.addTask { [self] in
                    var pass = pass

                    for token in candidates {
                        await price(token, pass: &pass)
                    }

                    return (blockchain, pass)
                }
            }

            for await (blockchain, pass) in group {
                passes[blockchain] = pass
            }
        }
    }

    /// Takes the first non-`nil` price, remembering each source's outcome.
    func price(_ candidates: Candidates, pass: inout Pass) async {
        let token = candidates.request.token

        for source in candidates.sources {
            let name = String(describing: type(of: source))

            if let error = pass.halted[source.id] {
                pass.fail(error, source: source, candidates: candidates)
                continue
            }

            do {
                if let usdPrice = try await source.usdPrice(token, rpcURL: candidates.request.rpcURL) {
                    Logger.prices.trace("\(token.symbol, privacy: .public): \(name, privacy: .public) -> \(usdPrice, privacy: .public)")
                    pass.record(.success(externalId: nil), source: source, request: candidates.request)
                    pass.prices[candidates.index] = ResolvedTokenPrice(
                        coinGeckoId: nil,
                        sourceId: source.id,
                        usdPrice: usdPrice
                    )

                    return
                }

                Logger.prices.trace("\(token.symbol, privacy: .public): \(name, privacy: .public) -> unsupported/no price")
            } catch {
                Logger.prices.trace("\(token.symbol, privacy: .public): \(name, privacy: .public) failed: \(String(describing: error), privacy: .public)")
                pass.fail(error, source: source, candidates: candidates)
            }
        }
    }

    /// Asks CoinGecko about all `candidates` together.
    func price(
        _ candidates: [Candidates],
        from coinGecko: CoinGeckoPriceSource,
        in passes: inout [Blockchain?: Pass]
    ) async {
        let prices = await coinGecko.resolvedPrices(candidates.map(\.request.token))

        for (token, price) in zip(candidates, prices) {
            let symbol = token.request.token.symbol
            var pass = passes[token.request.token.blockchain] ?? Pass()

            switch price {
            case let .success(.some(price)):
                Logger.prices.trace("\(symbol, privacy: .public): CoinGeckoPriceSource -> \(price.usdPrice, privacy: .public)")
                pass.record(.success(externalId: price.coinGeckoId), source: coinGecko, request: token.request)
                pass.prices[token.index] = ResolvedTokenPrice(
                    coinGeckoId: price.coinGeckoId,
                    sourceId: coinGecko.id,
                    usdPrice: price.usdPrice
                )

            case .success(.none):
                Logger.prices.trace("\(symbol, privacy: .public): CoinGeckoPriceSource -> unsupported/no price")
            case let .failure(error):
                Logger.prices.trace("\(symbol, privacy: .public): CoinGeckoPriceSource failed: \(String(describing: error), privacy: .public)")
                pass.fail(error, source: coinGecko, candidates: token)
            }

            passes[token.request.token.blockchain] = pass
        }
    }

    func save(_ results: [TokenSourceResult], at date: Date) async {
        guard let databaseService, !results.isEmpty else {
            return
        }

        do {
            try await databaseService.recordTokenSourceResults(kind: .price, results, at: date)
        } catch {
            Logger.prices.error("Cannot record price source outcomes: \(String(describing: error), privacy: .public)")
        }
    }

    /// Statuses aligned with `requests`; empty when they can't be read, so nothing is skipped.
    func statuses(for requests: [TokenPriceRequest]) async -> [[TokenSourceStatus]] {
        let empty = [[TokenSourceStatus]](repeating: [], count: requests.count)

        guard let databaseService else {
            return empty
        }

        do {
            return try await databaseService.fetchTokenSourceStatuses(kind: .price, for: requests.map(\.token))
        } catch {
            Logger.prices.error("Cannot read price source statuses: \(String(describing: error), privacy: .public)")
            return empty
        }
    }
}

struct ResolvedTokenPrice {
    let coinGeckoId: String?
    let sourceId: String
    let usdPrice: Decimal
}
