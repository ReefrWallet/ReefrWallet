import Foundation
import RequestPool
import RequestPoolTestServer
import WalletKit
@testable import ReefrWallet

/// A Solana node that answers `sendTransaction` as scripted, then lists the transactions it accepted.
actor SendTestNode {
    typealias Script = @Sendable (_ attempt: Int, _ request: TestRequest) -> TestReply

    private(set) var accepted: [String] = []
    private(set) var attempts = 0
    private(set) var historyRefusals = 0
    private let script: Script

    /// - Parameter script: The answer to each `sendTransaction`, counted from 1. Any but a JSON-RPC error means the
    ///   transaction landed.
    init(script: @escaping Script) {
        self.script = script
    }

    static func accepting(_ request: TestRequest) -> TestReply {
        .rpcResult(#""\#(Self.signature(in: request))""#, to: request)
    }

    static func rejecting(_ request: TestRequest, message: String = "Blockhash not found") -> TestReply {
        .rpcError(code: -32_002, message: message, to: request)
    }

    func refuseHistory(times: Int) {
        historyRefusals = times
    }

    func answer(_ request: TestRequest) -> TestReply {
        switch request.rpcMethod {
        case "sendTransaction":
            attempts += 1
            let reply = script(attempts, request)

            if reply.body.range(of: Data(#""error""#.utf8)) == nil {
                accepted.append(Self.signature(in: request))
            }

            return reply

        case "getSignatureStatuses":
            return .rpcResult(
                """
                {"context":{"slot":10},"value":[{"slot":10,"confirmations":null,"err":null,\
                "confirmationStatus":"finalized"}]}
                """,
                to: request
            )

        case "getSignaturesForAddress" where historyRefusals > 0:
            historyRefusals -= 1
            return .throttled(retryAfter: 1)

        case "getSignaturesForAddress":
            // Older pages are empty.
            let isFirstPage = request.body.range(of: Data(#""before""#.utf8)) == nil
            let rows = isFirstPage ? accepted.map { #"{"signature":"\#($0)","slot":10,"err":null}"# } : []
            return .rpcResult("[\(rows.joined(separator: ","))]", to: request)

        case "getTransaction":
            return .rpcResult("""
            {"slot":10,"blockTime":1794231827,"transaction":{"message":{"accountKeys":[\
            {"pubkey":"\(SendFixture.sender)","signer":true},{"pubkey":"\(SendFixture.recipient)","signer":false}],\
            "instructions":[]}},"meta":{"err":null,"fee":5000,"preBalances":[20000,0],"postBalances":[5000,10000],\
            "preTokenBalances":[],"postTokenBalances":[]}}
            """, to: request)

        case "getSlot": return .rpcResult("10", to: request)
        case "getBalance": return .rpcResult(#"{"context":{"slot":10},"value":5000}"#, to: request)
        case "getTokenAccountsByOwner": return .rpcResult(#"{"context":{"slot":10},"value":[]}"#, to: request)
        default: return .rpcError(code: -32_601, message: "Method not found", to: request)
        }
    }

    private static func signature(in request: TestRequest) -> String {
        guard
            let body = try? JSONSerialization.jsonObject(with: request.body) as? [String: Any],
            let encoded = (body["params"] as? [Any])?.first as? String,
            let wire = Data(base64Encoded: encoded),
            let signature = try? SolanaWireTransaction(parsing: wire).signatures.first
        else {
            return ""
        }

        return SolanaRPCClient.signatureString(signature)
    }
}

/// A Solana account on a ``SendTestNode``, and a signed transfer from it.
struct SendFixture {
    static let recipient = (try? TestnetAddresses.solana(1)) ?? ""
    static let sender = (try? TestnetAddresses.solana(0)) ?? ""

    let account: ReefrWallet.Account
    let databaseService: DatabaseService
    let node: SendTestNode
    let pool = RequestPool(storage: .none, tagsRequests: true)
    let server: TestServer
    let service: TransactionService
    let signature: Data
    let transaction: Data

    var identifier: String {
        SolanaRPCClient.signatureString(signature)
    }

    static func make(
        databaseService: DatabaseService? = nil,
        script: @escaping SendTestNode.Script
    ) async throws -> SendFixture {
        let databaseService = try databaseService ?? makeDatabaseService()
        let node = SendTestNode(script: script)
        let server = TestServer { await node.answer($0) }
        let keyStore = try await makeWatchOnlyKeyStore(databaseService: databaseService, name: "Send")

        var account = try await ReefrWallet.Account(
            address: sender,
            blockchain: .solana(.devnet),
            derivationPath: nil,
            keyStoreId: keyStore.id ?? { fatalError("No key store") }(),
            name: "Send",
            rpcURLOverride: server.start()
        )

        account.id = try await databaseService.insertAccount(account, keyStore: keyStore)

        // One signer, two accounts, a blockhash and no instructions.
        var message = Data([1, 0, 0, 2])
        message += try SolanaAddress(string: sender).rawBytes + SolanaAddress(string: recipient).rawBytes
        message += Data(repeating: 9, count: 32) + [0]

        return try SendFixture(
            account: account,
            databaseService: databaseService,
            node: node,
            server: server,
            service: TransactionService(databaseService: databaseService),
            signature: Data((0 ..< 64).map { _ in UInt8.random(in: 1 ... 255) }),
            transaction: JSONEncoder().encode(SolanaUnsignedTransaction(message: message))
        )
    }

    func history() async throws -> [WalletTransaction] {
        guard let id = account.id else {
            return []
        }

        return try await databaseService.fetchTransactions(accountId: id)
    }

    /// Sends the transfer with quotas of its own.
    func send(pauseLimit: Duration? = nil) async throws -> SentTransaction {
        try await pool.channel("sender").run("send", priority: .interactive, pauseLimit: pauseLimit) {
            try await service.sendTransaction(transaction, signature, account: account)
        }
    }

    /// Waits until the node has received `count` sends.
    func waitForAttempts(_ count: Int) async throws {
        while await node.attempts < count {
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}
