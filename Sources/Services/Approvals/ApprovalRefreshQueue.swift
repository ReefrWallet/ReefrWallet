import Foundation
import os
import SwiftData

/// Coalesces requests for each account while its background refresh is running.
final class ApprovalRefreshQueue: @unchecked Sendable {
    private let label: String
    private let lock = NSLock()
    private var pending: Set<PersistentIdentifier> = []
    private var running: Set<PersistentIdentifier> = []
    private var waiters: [PersistentIdentifier: [CheckedContinuation<Void, Never>]] = [:]

    init(label: String = "approvals") {
        self.label = label
    }

    func enqueue(_ account: Account, update: @escaping @Sendable (Account) async throws -> Void) {
        enqueue(account, waiter: nil, update: update)
    }

    /// Enqueues like ``enqueue(_:update:)`` and returns once the account's runs,
    /// including the rerun this request may have joined, are done.
    func enqueueAndWait(_ account: Account, update: @escaping @Sendable (Account) async throws -> Void) async {
        guard account.id != nil else {
            return
        }

        await withCheckedContinuation { continuation in
            enqueue(account, waiter: continuation, update: update)
        }
    }

    private func enqueue(
        _ account: Account,
        waiter: CheckedContinuation<Void, Never>?,
        update: @escaping @Sendable (Account) async throws -> Void
    ) {
        guard let id = account.id else {
            waiter?.resume()
            return
        }

        let shouldStart = lock.withLock {
            if let waiter {
                waiters[id, default: []].append(waiter)
            }

            if running.insert(id).inserted {
                return true
            }

            pending.insert(id)
            return false
        }

        guard shouldStart else {
            return
        }

        Task {
            var finished: [CheckedContinuation<Void, Never>] = []

            repeat {
                do {
                    try await update(account)
                } catch {
                    Logger.approvals.error("\(account.name, privacy: .public) \(self.label, privacy: .public): \(String(describing: error), privacy: .public)")
                }
            } while lock.withLock({
                if pending.remove(id) != nil {
                    return true
                }

                running.remove(id)
                finished = waiters.removeValue(forKey: id) ?? []
                return false
            })

            finished.forEach { $0.resume() }
        }
    }
}
