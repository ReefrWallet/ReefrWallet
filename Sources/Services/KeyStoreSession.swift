//
//  KeyStoreSession.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 26.11.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import Foundation
import LocalAuthentication
import SwiftData

/// Keeps local key-store secrets open for one action flow (a sheet), so the
/// user authenticates once per flow rather than once per key use (ADR-078).
///
/// Bind it around the flow's work with ``run(_:)``; ``KeyStore/localEntropy(reason:)``
/// reads ``current``. Concurrent first uses share one prompt. ``end()`` wipes
/// the session's copy of each secret and drops in-flight opens; the owner
/// calls it when the flow closes, and it also runs after ``idleTimeout`` and
/// when the app goes to the background. Secrets, seeds and roots already
/// handed to callers are their own copies.
actor KeyStoreSession {
    @TaskLocal static var current: KeyStoreSession?

    static let idleTimeout = Duration.seconds(120)

    private enum Entry {
        case open(Data)
        case opening(Task<Data, Error>, LAContext)
    }

    private let idleTimeout: Duration
    private let keyVault: KeyVault
    private var entries: [PersistentIdentifier: Entry] = [:]
    private var generation = 0
    private var idleTask: Task<Void, Never>?

    init(keyVault: KeyVault = DI.injectOrFail(KeyVault.self), idleTimeout: Duration = KeyStoreSession.idleTimeout) {
        self.idleTimeout = idleTimeout
        self.keyVault = keyVault
        KeyStoreSessionRegistry.shared.add(self)
    }

    deinit {
        for case let .open(secret) in entries.values {
            var secret = secret
            secret.resetBytes(in: 0 ..< secret.count)
        }
    }

    /// Ends every live session, e.g. when the app goes to the background.
    static func endAll() {
        for session in KeyStoreSessionRegistry.shared.sessions {
            Task { await session.end() }
        }
    }

    /// Runs `body` in a new session that ends when `body` returns: one
    /// prompt for one action, however many key uses it makes.
    static func scoped<T, E: Error>(_ body: () async throws(E) -> T) async throws(E) -> T {
        let session = KeyStoreSession()
        let result: Result<T, E> = await $current.withValue(session) {
            do throws(E) {
                return try await .success(body())
            } catch {
                return .failure(error)
            }
        }

        await session.end()
        return try result.get()
    }

    /// Runs `body` with this session as ``current``.
    nonisolated func run<T>(_ body: () async throws -> T) async rethrows -> T {
        try await Self.$current.withValue(self) {
            try await body()
        }
    }

    /// Adds a secret the flow already holds (a just-restored phrase), so
    /// using it needs no prompt.
    func seed(keyStoreId: PersistentIdentifier, secret: Data) {
        wipe(keyStoreId)
        entries[keyStoreId] = .open(secret)
        touch()
    }

    /// The secret of `keyStore`: cached, joined from an open in progress, or
    /// opened now with one prompt.
    ///
    /// - Throws: `CancellationError` when ``end()`` ran while it was opening,
    ///   or the vault's error.
    func secret(for keyStore: KeyStore, reason: String) async throws -> Data {
        guard let id = keyStore.id, let sealed = keyStore.sealedEntropy else {
            throw ReefrError.invalidData
        }

        touch()
        let generation = generation
        let task: Task<Data, Error>

        switch entries[id] {
        case let .open(secret):
            return secret
        case let .opening(opening, _):
            task = opening
        case nil:
            let context = LAContext()
            let keyVault = keyVault
            task = Task { try await keyVault.open(sealed, reason: reason, context: context) }
            entries[id] = .opening(task, context)
        }

        let secret: Data

        do {
            secret = try await task.value
        } catch {
            if generation == self.generation, case .opening = entries[id] {
                entries[id] = nil
            }

            throw error
        }

        guard generation == self.generation else {
            throw CancellationError()
        }

        if case .opening = entries[id] {
            entries[id] = .open(secret)
        }

        return secret
    }

    /// Wipes cached secrets and drops opens in progress; a later use opens
    /// again.
    func end() {
        generation += 1
        idleTask?.cancel()
        idleTask = nil

        for id in Array(entries.keys) {
            wipe(id)
        }
    }

    private func touch() {
        idleTask?.cancel()
        let idleTimeout = idleTimeout
        idleTask = Task { [weak self] in
            try? await Task.sleep(for: idleTimeout)

            guard !Task.isCancelled else {
                return
            }

            await self?.end()
        }
    }

    private func wipe(_ id: PersistentIdentifier) {
        switch entries.removeValue(forKey: id) {
        case var .open(secret):
            secret.resetBytes(in: 0 ..< secret.count)
        case let .opening(task, context):
            task.cancel()
            context.invalidate()
        case nil:
            break
        }
    }
}

/// Weak references to live sessions, for ``KeyStoreSession/endAll()``.
private final class KeyStoreSessionRegistry: @unchecked Sendable {
    static let shared = KeyStoreSessionRegistry()

    private let lock = NSLock()
    private let table = NSHashTable<AnyObject>.weakObjects()

    var sessions: [KeyStoreSession] {
        lock.withLock { table.allObjects.compactMap { $0 as? KeyStoreSession } }
    }

    func add(_ session: KeyStoreSession) {
        lock.withLock { table.add(session) }
    }
}
