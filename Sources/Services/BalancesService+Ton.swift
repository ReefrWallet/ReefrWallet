//
//  BalancesService+Ton.swift
//  Reefr Wallet
//
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import BigInt
import os
import WalletKit

extension BalancesService {
    /// The held tokens (non-zero stored balance) whose snapshot entry is absent or zero, by their stored address.
    static func unprovenHoldings(_ held: [(address: String, amount: BigUInt)], listed: [String: BigUInt]) -> [String] {
        held.compactMap { holding in
            guard holding.amount != 0, let identity = tonIdentity(holding.address) else {
                return nil
            }

            return (listed[identity] ?? 0) == 0 ? holding.address : nil
        }
    }

    /// The amounts `read` returns per address, without those whose read fails, and why they did.
    static func readOnChain(
        _ addresses: [String],
        read: (String) async throws -> BigUInt
    ) async -> (amounts: [String: BigUInt], errors: [any Swift.Error]) {
        var amounts: [String: BigUInt] = [:]
        var errors: [any Swift.Error] = []

        for address in addresses {
            do {
                amounts[address] = try await read(address)
            } catch {
                Logger.balances.error("on-chain balance of \(address, privacy: .public) unavailable, keeping the stored one: \(String(describing: error), privacy: .public)")
                errors.append(error)
            }
        }

        return (amounts, errors)
    }

    /// A TON address is case-sensitive and carries flags, so it is compared by workchain and hash.
    static func tonIdentity(_ address: String) -> String? {
        guard let parsed = try? TonAddress(string: address) else {
            return nil
        }

        return "\(parsed.workchain):\(parsed.hash.map { String(format: "%02x", $0) }.joined())"
    }
}
