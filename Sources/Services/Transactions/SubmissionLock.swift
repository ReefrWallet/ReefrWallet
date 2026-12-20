//
//  SubmissionLock.swift
//  Reefr Wallet
//
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import Foundation

/// Runs the sends of one transaction one after another, together with saving and removing their records.
///
/// A send removes the record it created when it is refused. Were another send of the same transaction under way, it
/// would rely on that record, and lose it although it may have landed. See ADR-085.
actor SubmissionLock {
    private struct Waiter {
        let continuation: CheckedContinuation<Void, any Error>
        let id: UUID
    }

    private static let shared = SubmissionLock()
    /// The transaction the current task holds, so that a send may lock what its caller already has.
    @TaskLocal private static var held: String?

    /// Who waits for each transaction being sent. One without an entry is free.
    private var waiters: [String: [Waiter]] = [:]

    /// Runs `body` once no other send of the transaction `identifier` is running.
    ///
    /// - Throws: `CancellationError` if cancelled while waiting, or what `body` throws.
    nonisolated(nonsending) static func hold<Value>(
        _ identifier: String,
        _ body: nonisolated(nonsending) () async throws -> Value
    ) async throws -> Value {
        guard held != identifier else {
            return try await body()
        }

        try await shared.acquire(identifier)

        do {
            let value = try await $held.withValue(identifier, operation: body)
            await shared.release(identifier)
            return value
        } catch {
            await shared.release(identifier)
            throw error
        }
    }

    private func acquire(_ identifier: String) async throws {
        guard waiters[identifier] != nil else {
            waiters[identifier] = []
            return
        }

        let id = UUID()

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                if _Concurrency.Task.isCancelled {
                    continuation.resume(throwing: CancellationError())
                } else {
                    waiters[identifier]?.append(Waiter(continuation: continuation, id: id))
                }
            }
        } onCancel: {
            _Concurrency.Task { await self.cancel(id, identifier) }
        }
    }

    private func cancel(_ id: UUID, _ identifier: String) {
        guard let index = waiters[identifier]?.firstIndex(where: { $0.id == id }) else {
            return
        }

        waiters[identifier]?.remove(at: index).continuation.resume(throwing: CancellationError())
    }

    private func release(_ identifier: String) {
        guard waiters[identifier]?.isEmpty == false else {
            waiters[identifier] = nil
            return
        }

        waiters[identifier]?.removeFirst().continuation.resume()
    }
}
