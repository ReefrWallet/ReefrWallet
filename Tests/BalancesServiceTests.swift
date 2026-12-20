import BigInt
import Foundation
import RequestPoolTestServer
import SwiftData
import Testing
import WalletKit
import WalletKitTesting
@testable import ReefrWallet

@Suite(.timeLimit(.minutes(1)))
struct BalancesServiceTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["TRONGRID_API_KEY"] != nil))
    func updateBalancesPersistsFundedNileNativeBalance() async throws {
        let apiKey = try #require(ProcessInfo.processInfo.environment["TRONGRID_API_KEY"])
        let previousAPIKey = UserDefaults.standard.string(forKey: "TronGridAPIKey")
        UserDefaults.standard.set(apiKey, forKey: "TronGridAPIKey")
        defer { UserDefaults.standard.set(previousAPIKey, forKey: "TronGridAPIKey") }

        let databaseService = try makeDatabaseService()
        let balancesService = BalancesService(databaseService: databaseService)
        let keyStoreId = try await databaseService.insertKeyStore(makeKeyStore())
        let keyStore = makeKeyStore(id: keyStoreId)
        var account = makeTronAccount(keyStoreId: keyStoreId)
        account.id = try await databaseService.insertAccount(account, keyStore: keyStore)
        let accountId = try #require(account.id)

        for token in tronTestTokens {
            _ = try await databaseService.insertToken(token, blockchain: account.blockchain)
        }

        try await databaseService.saveTransactions(
            [
                BlockchainTransaction(
                    identifier: "tron-token-candidates",
                    status: .confirmed,
                    effects: tronTestTokens.enumerated().map { index, token in
                        BlockchainTransactionEffect(
                            index: UInt64(index),
                            kind: .tokenTransfer,
                            assetIdentifier: token.address,
                            amount: "1"
                        )
                    }
                )
            ],
            for: account
        )

        try await balancesService.updateBalances(account)

        let balances = try await databaseService.fetchBalances(accountId: accountId)
        let nativeBalance = try #require(balances.first(where: { $0.token.isNativeToken }))
        #expect(nativeBalance.amount > 0)
        #expect(nativeBalance.token.symbol == "TRX")
        for token in tronTestTokens {
            let balance = try #require(balances.first(where: { $0.token.address == token.address }))
            #expect(balance.amount > 0, "Expected a positive \(token.symbol) balance for the Nile test account.")
        }
    }

    @Test(.localNode)
    func updateBalancesPersistsAnvilNativeBalanceAndUsdValuesAggregate() async throws {
        let repositoryURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        let node = try await EthereumNode.start(
            port: 8_548,
            workingDirectory: repositoryURL
        )

        defer { node.stop() }

        let databaseService = try makeDatabaseService()
        let balancesService = BalancesService(databaseService: databaseService)

        let keyStoreId = try await databaseService.insertKeyStore(makeKeyStore())
        let keyStore = makeKeyStore(id: keyStoreId)
        let blockchain = Blockchain.evm(.custom(node.chainId))
        var account = makeAccount(keyStoreId: keyStoreId, blockchain: blockchain, endpointURL: node.endpoint)
        let accountId = try await databaseService.insertAccount(account, keyStore: keyStore)
        account.id = accountId

        let address = try EthereumAddress(string: account.address)
        let nativeAmount = BigUInt(5_000_000_000_000_000_000)

        try await node.setBalance(address, wei: nativeAmount)
        try await balancesService.updateBalances(account)

        let updatedBalances = try await databaseService.fetchBalances(accountId: accountId)
        let updatedBalance = try #require(updatedBalances.first)

        #expect(updatedBalances.count == 1)
        #expect(updatedBalance.amount == nativeAmount)
        #expect(updatedBalance.token.isNativeToken)
        #expect(try await balancesService.usdValue(accountId: accountId) == 0)
        #expect(try await balancesService.usdValue(keyStoreId: keyStoreId) == 0)

        let pricedNativeToken = Token(
            address: nil,
            blockchain: blockchain,
            decimalsCount: 18,
            imageURL: nil,
            isHidden: false,
            isIncludedInBalance: true,
            isNativeToken: true,
            name: updatedBalance.token.name,
            symbol: updatedBalance.token.symbol,
            usdPrice: 2_000
        )

        try await databaseService.updateTokenPrices([pricedNativeToken])

        #expect(try await balancesService.usdValue(accountId: accountId) == 10_000)
        #expect(try await balancesService.usdValue(keyStoreId: keyStoreId) == 10_000)
    }

    @Test
    func usdValueThrowsWhenTheAccountOrKeyStoreDoesNotExist() async throws {
        let databaseService = try makeDatabaseService()
        let balancesService = BalancesService(databaseService: databaseService)
        let keyStoreId = try await databaseService.insertKeyStore(makeKeyStore())
        let keyStore = makeKeyStore(id: keyStoreId)

        var account = makeAccount(
            keyStoreId: keyStoreId,
            blockchain: .evm(.custom(31_337)),
            endpointURL: URL(string: "http://localhost:8548")!
        )

        account.id = try await databaseService.insertAccount(account, keyStore: keyStore)
        let accountId = try #require(account.id)

        try await databaseService.deleteAccount(id: accountId)
        try await databaseService.deleteKeyStore(id: keyStoreId)

        await #expect(throws: ReefrError.notFound) {
            try await balancesService.usdValue(accountId: accountId)
        }

        await #expect(throws: ReefrError.notFound) {
            try await balancesService.usdValue(keyStoreId: keyStoreId)
        }
    }
}

private extension BalancesServiceTests {
    func makeDatabaseService() throws -> DatabaseService {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try ModelContainer(
            for: AccountModel.self,
            ApprovalModel.self,
            ApprovalScanModel.self,
            DefiPositionModel.self,
            NFTModel.self,
            NFTPendingSendModel.self,
            NFTScanModel.self,
            NFTTransferEventModel.self,
            BalanceModel.self,
            BlockchainModel.self,
            KeyStoreModel.self,
            TokenModel.self,
            SavedAddressModel.self,
            StakingModel.self,
            WalletTransactionModel.self,
            WalletTransactionEffectModel.self,
            WalletTransactionSyncStateModel.self,
            configurations: configuration
        )

        return DatabaseService(modelContainer: container)
    }

    func makeKeyStore(id: PersistentIdentifier? = nil) -> KeyStore {
        KeyStore(
            deviceId: nil,
            id: id,
            kind: .watchOnly,
            name: "Anvil Test Key Store",
            transport: nil,
            vendor: nil
        )
    }

    func makeAccount(
        keyStoreId: PersistentIdentifier,
        blockchain: Blockchain,
        endpointURL: URL
    ) -> ReefrWallet.Account {
        Account(
            address: "0xf39fd6e51aad88f6f4ce6ab8827279cfffb92266",
            blockchain: blockchain,
            derivationPath: nil,
            keyStoreId: keyStoreId,
            name: "Anvil Test Account",
            rpcURLOverride: endpointURL
        )
    }

    func makeTronAccount(keyStoreId: PersistentIdentifier) -> ReefrWallet.Account {
        Account(
            address: "TGtcCdz2aV9vvCEtQL5BY8z2BnLi4oJ3sK",
            blockchain: .tron(.testnet),
            derivationPath: nil,
            keyStoreId: keyStoreId,
            name: "Funded Nile Watch-Only"
        )
    }

    var tronTestTokens: [Token] {
        [
            Token(
                address: "TF17BgPaZYbz8oxbjhriubPDsA7ArKoLX3",
                blockchain: .tron(.testnet),
                decimalsCount: 18,
                imageURL: nil,
                isHidden: false,
                isIncludedInBalance: true,
                isNativeToken: false,
                name: "JUST",
                symbol: "JST",
                usdPrice: nil
            ),
            Token(
                address: "TXYZopYRdj2D9XRtbG411XZZ3kM5VkAeBf",
                blockchain: .tron(.testnet),
                decimalsCount: 6,
                imageURL: nil,
                isHidden: false,
                isIncludedInBalance: true,
                isNativeToken: false,
                name: "Tether USD",
                symbol: "USDT",
                usdPrice: nil
            )
        ]
    }

    /// The date only moves once every balance of a refresh is saved.
    @Test func balancesAreDatedOnlyAfterACompleteRefresh() async throws {
        let refusesTokens = Switch()
        let server = TestServer { request in
            switch request.rpcMethod {
            case "eth_getBalance":
                .rpcResult(#""0x5""#, to: request)
            case "eth_call" where await refusesTokens.isOn:
                .rpcError(code: -32_000, message: "header not found", to: request)
            default:
                .rpcResult(#""0x\#(String(repeating: "0", count: 63))7""#, to: request)
            }
        }

        let databaseService = try makeDatabaseService()
        let balancesService = BalancesService(databaseService: databaseService)
        let keyStoreId = try await databaseService.insertKeyStore(makeKeyStore())
        let blockchain = Blockchain.evm(.custom(31_337))

        var account = try await makeAccount(keyStoreId: keyStoreId, blockchain: blockchain, endpointURL: server.start())
        let accountId = try await databaseService.insertAccount(account, keyStore: makeKeyStore(id: keyStoreId))
        account.id = accountId

        let token = Token(
            address: "0x1111111111111111111111111111111111111111",
            blockchain: blockchain,
            decimalsCount: 18,
            imageURL: nil,
            isHidden: false,
            isIncludedInBalance: true,
            isNativeToken: false,
            name: "Test",
            symbol: "TST",
            usdPrice: nil
        )

        _ = try await databaseService.insertToken(token, blockchain: blockchain)
        try await databaseService.saveBalance(Balance(account: account, amount: 1, token: token, usdValue: nil))

        await refusesTokens.set(true)

        await #expect(throws: (any Error).self) {
            try await balancesService.updateBalances(account)
        }

        // The native balance did arrive.
        #expect(try await databaseService.fetchBalances(accountId: accountId).contains { $0.amount == 5 })
        #expect(try await databaseService.balancesUpdatedAt(accountId: accountId) == nil)

        await refusesTokens.set(false)
        let start = Date.now
        try await balancesService.updateBalances(account)
        let updatedAt = try #require(try await databaseService.balancesUpdatedAt(accountId: accountId))
        #expect(updatedAt >= start)
        #expect(try await databaseService.fetchBalances(accountId: accountId).contains { $0.amount == 7 })

        await refusesTokens.set(true)

        await #expect(throws: (any Error).self) {
            try await balancesService.updateBalances(account)
        }

        #expect(try await databaseService.balancesUpdatedAt(accountId: accountId) == updatedAt)
        await server.stop()
    }

    @Test func aFailedOnChainReadLeavesThatTokenOutSoItsStoredBalanceStays() async {
        struct Offline: Error {}

        let read = await BalancesService.readOnChain(["a", "b", "c"]) {
            switch $0 {
            case "a": 0
            case "b": throw Offline()
            default: 7
            }
        }

        #expect(read.amounts == ["a": 0, "c": 7])
        #expect(read.errors.count == 1)
    }

    @Test func tonAddressesAreComparedByWorkchainAndHashNotByTheirText() throws {
        let hash = Data(repeating: 9, count: 32)
        let bounceable = try TonAddress(workchain: 0, hash: hash, isBounceable: true, isTestOnly: true).string
        let plain = try TonAddress(workchain: 0, hash: hash, isBounceable: false, isTestOnly: true).string
        let other = try TonAddress(workchain: -1, hash: hash, isBounceable: true, isTestOnly: true).string

        #expect(bounceable != plain)
        #expect(BalancesService.tonIdentity(bounceable) == BalancesService.tonIdentity(plain))
        #expect(BalancesService.tonIdentity(bounceable) != BalancesService.tonIdentity(other))
    }

    @Test func aHeldTokenOmittedOrListedAsZeroIsVerifiedBeforeItsBalanceChanges() throws {
        let hash = { (byte: UInt8) in Data(repeating: byte, count: 32) }
        func address(_ byte: UInt8, bounceable: Bool = true) throws -> String {
            try TonAddress(workchain: 0, hash: hash(byte), isBounceable: bounceable, isTestOnly: true).string
        }

        let omitted = try address(1)
        let listedZero = try address(2)
        let listedFunded = try address(3)
        let wasZero = try address(4)
        let listed: [String: BigUInt] = try [
            #require(BalancesService.tonIdentity(listedZero)): 0,
            #require(BalancesService.tonIdentity(listedFunded)): 5
        ]

        // The snapshot may encode a master differently from the stored row.
        let aliased = try address(2, bounceable: false)
        let suspects = BalancesService.unprovenHoldings(
            [(omitted, 9), (aliased, 9), (listedFunded, 9), (wasZero, 0)],
            listed: listed
        )

        #expect(suspects == [omitted, aliased])
    }

    @Test func aTonMasterInAnotherEncodingIsTheSameStoredToken() throws {
        let hash = Data(repeating: 9, count: 32)
        let bounceable = try TonAddress(workchain: 0, hash: hash, isBounceable: true).string
        let plain = try TonAddress(workchain: 0, hash: hash, isBounceable: false).string

        #expect(DatabaseService.isSameToken(bounceable, plain, .ton(.testnet)))
        #expect(!DatabaseService.isSameToken("0xAb", "0xab", .evm(.ethereum(.mainnet))))
        #expect(DatabaseService.isSameToken("0xab", "0xab", .evm(.ethereum(.mainnet))))
    }
}

private actor Switch {
    private(set) var isOn = false

    func set(_ isOn: Bool) {
        self.isOn = isOn
    }
}
