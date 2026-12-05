import Foundation
import LocalAuthentication
import Synchronization
import Testing
import WalletKit
@testable import ReefrWallet

/// Counts opens; each open waits `delay` first.
private final class CountingVault: KeyVault, @unchecked Sendable {
    let delay: Duration
    private let count = Mutex(0)

    init(delay: Duration = .zero) {
        self.delay = delay
    }

    var opens: Int {
        count.withLock { $0 }
    }

    func discard(_ sealed: Data) {}

    func open(_ sealed: Data, reason: String, context: LAContext) async throws -> Data {
        count.withLock { $0 += 1 }
        try await Task.sleep(for: delay)
        return sealed
    }

    func seal(_ secret: Data) throws -> Data {
        secret
    }
}

@Suite(.timeLimit(.minutes(1)))
struct KeyStoreSessionTests {
    private let keyStore: KeyStore

    init() async throws {
        keyStore = try await makeLocalKeyStore(databaseService: try makeDatabaseService())
    }

    @Test func concurrentUsesShareOnePrompt() async throws {
        let vault = CountingVault(delay: .milliseconds(100))
        let session = KeyStoreSession(keyVault: vault)
        let keyStore = keyStore

        let secrets = try await withThrowingTaskGroup(of: Data.self) { group in
            for _ in 0..<5 {
                group.addTask { try await session.secret(for: keyStore, reason: "test") }
            }

            return try await group.reduce(into: []) { $0.append($1) }
        }

        #expect(vault.opens == 1)
        #expect(Set(secrets) == [try #require(keyStore.sealedEntropy)])
        _ = try await session.secret(for: keyStore, reason: "test")
        #expect(vault.opens == 1)
    }

    @Test func endingDuringAnOpenDropsItsResult() async throws {
        let vault = CountingVault(delay: .milliseconds(300))
        let session = KeyStoreSession(keyVault: vault)
        let keyStore = keyStore

        let pending = Task { try await session.secret(for: keyStore, reason: "test") }
        try await Task.sleep(for: .milliseconds(50))
        await session.end()

        await #expect(throws: CancellationError.self) {
            try await pending.value
        }

        _ = try await session.secret(for: keyStore, reason: "test")
        #expect(vault.opens == 2)
    }

    @Test func theIdleTimeoutEndsTheSession() async throws {
        let vault = CountingVault()
        let session = KeyStoreSession(keyVault: vault, idleTimeout: .milliseconds(100))

        _ = try await session.secret(for: keyStore, reason: "test")
        try await Task.sleep(for: .milliseconds(300))
        _ = try await session.secret(for: keyStore, reason: "test")

        #expect(vault.opens == 2)
    }

    @Test func aSeededSecretNeedsNoPrompt() async throws {
        let vault = CountingVault()
        let session = KeyStoreSession(keyVault: vault)
        let secret = Data(repeating: 7, count: 16)
        await session.seed(keyStoreId: try #require(keyStore.id), secret: secret)

        let entropy = try await session.run { try await keyStore.localEntropy() }

        #expect(entropy == secret)
        #expect(vault.opens == 0)
    }

    @Test func scopedSessionsEndWithTheirAction() async throws {
        let vault = CountingVault()
        let session = KeyStoreSession(keyVault: vault)

        try await session.run {
            _ = try await keyStore.localEntropy()
            _ = try await keyStore.localSeed()
            _ = try await keyStore.localCardanoRoot()
        }

        #expect(vault.opens == 1)
        await session.end()

        _ = try await session.run { try await keyStore.localEntropy() }
        #expect(vault.opens == 2)
    }
}
