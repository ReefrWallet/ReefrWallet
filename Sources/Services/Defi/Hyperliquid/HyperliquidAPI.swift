//
//  HyperliquidAPI.swift
//  Reefr Wallet
//
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import Foundation
import RequestPool

/// The HyperCore network behind a HyperEVM account. See ADR-076.
enum HyperliquidNetwork: String, Codable {
    case mainnet
    case testnet

    var origin: String {
        switch self {
        case .mainnet: "https://api.hyperliquid.xyz"
        case .testnet: "https://api.hyperliquid-testnet.xyz"
        }
    }
}

/// One `POST /info` query.
enum HyperliquidRequest: Hashable {
    case allPerpMetas
    case borrowLendUserState(user: String)
    case clearinghouseState(user: String, dex: String)
    case delegatorSummary(user: String)
    case perpDexs
    case spotClearinghouseState(user: String)
    case spotMetaAndAssetCtxs
    case userAbstraction(user: String)
    case userVaultEquities(user: String)

    /// The request body: `type` plus `user`/`dex` where needed.
    var body: [String: String] {
        switch self {
        case .allPerpMetas, .perpDexs, .spotMetaAndAssetCtxs:
            ["type": type]
        case let .borrowLendUserState(user), let .delegatorSummary(user), let .spotClearinghouseState(user),
             let .userAbstraction(user), let .userVaultEquities(user):
            ["type": type, "user": user]
        case let .clearinghouseState(user, dex):
            ["dex": dex, "type": type, "user": user]
        }
    }

    var type: String {
        switch self {
        case .allPerpMetas: "allPerpMetas"
        case .borrowLendUserState: "borrowLendUserState"
        case .clearinghouseState: "clearinghouseState"
        case .delegatorSummary: "delegatorSummary"
        case .perpDexs: "perpDexs"
        case .spotClearinghouseState: "spotClearinghouseState"
        case .spotMetaAndAssetCtxs: "spotMetaAndAssetCtxs"
        case .userAbstraction: "userAbstraction"
        case .userVaultEquities: "userVaultEquities"
        }
    }

    /// The documented REST weight.
    var weight: Double {
        switch self {
        case .clearinghouseState, .spotClearinghouseState: 2
        case .allPerpMetas, .borrowLendUserState, .delegatorSummary, .perpDexs, .spotMetaAndAssetCtxs,
             .userAbstraction, .userVaultEquities: 20
        }
    }
}

// MARK: - Client

/// Raw `/info` responses, so tests can serve recorded fixtures.
protocol HyperliquidInfoClient: Sendable {
    func data(_ request: HyperliquidRequest, network: HyperliquidNetwork) async throws -> Data
}

extension HyperliquidInfoClient {
    func decoded<Value: Decodable>(
        _ request: HyperliquidRequest,
        network: HyperliquidNetwork,
        as type: Value.Type = Value.self
    ) async throws -> Value {
        try await data(request, network: network).decoded()
    }
}

struct LiveHyperliquidInfoClient: HyperliquidInfoClient {
    static let shared = LiveHyperliquidInfoClient()

    /// Replaces the network's server, for tests.
    var baseURL: URL?

    func data(_ request: HyperliquidRequest, network: HyperliquidNetwork) async throws -> Data {
        guard let url = baseURL ?? URL(string: network.origin) else {
            throw ReefrError.invalidData
        }

        var httpRequest = URLRequest(url: url.appending(path: "info"))
        httpRequest.httpBody = try request.body.encoded()
        httpRequest.httpMethod = "POST"
        httpRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")

        return try await RequestChannel.ambient.data(
            httpRequest,
            from: ProviderEndpoints.hyperliquidInfo(url),
            cost: request.weight,
            replay: .reads
        )
    }
}
