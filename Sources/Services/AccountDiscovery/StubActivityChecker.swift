//
//  StubActivityChecker.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 26.11.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

#if DEBUG
import WalletKit

/// `--stub-account-discovery` (UI tests): no network; only Ethereum account
/// 0 of the "abandon … about" test phrase counts as used.
struct StubActivityChecker: AccountActivityChecking {
    private static let used = "0x9858EfFD232B4033E47d90003D41EC34EcaEda94"

    func coverageLimit(of blockchain: Blockchain) -> String? {
        nil
    }

    func evidence(_ addresses: [String], on blockchain: Blockchain) async throws -> [ActivityEvidence] {
        addresses.map { blockchain == .evm(.ethereum(.mainnet)) && $0 == Self.used ? .used : .unused }
    }

    func unavailability(of blockchain: Blockchain) -> String? {
        nil
    }
}
#endif
