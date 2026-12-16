//
//  RequestChannels.swift
//  Reefr Wallet
//
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import Foundation
import RequestPool

/// Shares of each server's rate. `Priority.critical` goes before all of them and is kept for submissions, which
/// WalletKit marks itself. Work outside an activity gets `Priority.standard`, equal to `interactive`.
extension Priority {
    static let approvals = Priority.weighted("approvals", 4)
    static let backfill = Priority.weighted("backfill", 1)
    static let balances = Priority.weighted("balances", 8)
    static let confirmation = Priority.weighted("confirmation", 12)
    static let interactive = Priority.weighted("interactive", 16)
    static let nfts = Priority.weighted("nfts", 2)
    static let polling = Priority.weighted("polling", 8)
    static let prices = Priority.weighted("prices", 3)
}

extension RequestChannel {
    /// The calling activity's channel, or the app's own outside any.
    static var ambient: RequestChannel {
        current ?? RequestPool.shared.channel("app")
    }

    /// Prices, token identities and listings, which belong to no account.
    static var market: RequestChannel {
        RequestPool.shared.channel("market")
    }

    static func account(_ account: Account) -> RequestChannel {
        RequestPool.shared.channel(name(of: account))
    }

    /// Forgets the status of deleted `accounts`.
    static func removeAccounts(_ accounts: [Account]) {
        for account in accounts {
            RequestPool.shared.removeChannel(name(of: account))
        }
    }

    private static func name(of account: Account) -> String {
        "account " + (account.id.map { String($0.hashValue) } ?? account.address)
    }
}

// MARK: - HTTP

extension RequestChannel {
    /// The body of a 2xx reply. Cancellation is thrown as `CancellationError`.
    func data(
        _ request: URLRequest,
        from endpoint: RequestEndpoint,
        cost: Double = 1,
        replay: ReplayPolicy? = nil,
        session: URLSession? = nil
    ) async throws -> Data {
        do {
            return try await send(request, to: endpoint, cost: cost, replay: replay, session: session).data
        } catch RequestPoolError.interrupted(.cancelled), RequestPoolError.notSent(.cancelled) {
            throw CancellationError()
        }
    }

    /// The decoded JSON reply to a GET, with snake case keys converted.
    func get<Value: Decodable>(
        _ url: URL,
        query: [String: String] = [:],
        headers: [String: String] = [:],
        from endpoint: RequestEndpoint,
        session: URLSession? = nil
    ) async throws -> Value {
        var request = URLRequest(url: url.appending(query: query))

        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }

        return try await data(request, from: endpoint, session: session).decoded()
    }
}

extension URL {
    /// Escapes everything reserved: `URLQueryItem` leaves `+`, which servers read as a space.
    func appending(query: [String: String]) -> URL {
        guard !query.isEmpty, var components = URLComponents(url: self, resolvingAgainstBaseURL: false) else {
            return self
        }

        let unreserved = CharacterSet(charactersIn: "-._~").union(.asciiAlphanumerics)
        components.percentEncodedQueryItems = query.sorted { $0.key < $1.key }.map { name, value in
            URLQueryItem(
                name: name.addingPercentEncoding(withAllowedCharacters: unreserved) ?? name,
                value: value.addingPercentEncoding(withAllowedCharacters: unreserved)
            )
        }

        return components.url ?? self
    }
}

private extension CharacterSet {
    static let asciiAlphanumerics = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"
    )
}
