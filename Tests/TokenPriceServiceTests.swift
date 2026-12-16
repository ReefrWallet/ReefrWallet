import Foundation
import RequestPool
import Testing
import WalletKit
@testable import ReefrWallet

@Suite(.serialized, .timeLimit(.minutes(1)))
struct TokenPriceServiceTests {
    @Test func usesTheFirstApplicableSource() async throws {
        let service = TokenPriceService(sources: [
            StubPriceSource(price: 1),
            StubPriceSource(price: 2)
        ])

        let price = try await service.usdPrice(testToken, rpcURL: testRPCURL)

        #expect(price == 1)
    }

    @Test func continuesAfterASourceFailure() async throws {
        let service = TokenPriceService(sources: [
            StubPriceSource(shouldThrow: true),
            StubPriceSource(price: 2)
        ])

        let price = try await service.usdPrice(testToken, rpcURL: testRPCURL)

        #expect(price == 2)
    }

    @Test func continuesWhenASourceDoesNotSupportTheRequest() async throws {
        let service = TokenPriceService(sources: [
            StubPriceSource(),
            StubPriceSource(price: 2)
        ])

        let price = try await service.usdPrice(testToken, rpcURL: testRPCURL)

        #expect(price == 2)
    }

    @Test func failsWhenNoSourceSupportsTheRequest() async {
        let service = TokenPriceService(sources: [StubPriceSource()])

        await #expect(throws: WalletKitError.self) {
            _ = try await service.usdPrice(testToken, rpcURL: testRPCURL)
        }
    }

    @Test func aProviderOutageIsNotHiddenByALaterOrdinaryFailure() async {
        let outage = TransportError.status(.stub(503))
        let node = BlockchainClientError.serverError(status: 503)

        for first in [outage as any Swift.Error, node] {
            let service = TokenPriceService(sources: [
                StubPriceSource(error: first),
                StubPriceSource(id: "other", error: StubError.failed)
            ])

            do {
                _ = try await service.usdPrice(testToken, rpcURL: testRPCURL)
                Issue.record("expected a failure")
            } catch {
                #expect(error.isProviderWide)
            }
        }
    }

    @Test func triesTheLastSuccessfulSourceFirst() async throws {
        let service = TokenPriceService(sources: [
            StubPriceSource(id: "first", price: 1),
            StubPriceSource(id: "second", price: 2)
        ])

        var token = testToken
        token.priceSourceId = "second"
        let price = try await service.resolvedPrice(token, rpcURL: testRPCURL)

        #expect(price.usdPrice == 2)
        #expect(price.sourceId == "second")
    }

    @Test func fallsBackToRegistryOrderWhenTheLastSourceFails() async throws {
        let service = TokenPriceService(sources: [
            StubPriceSource(id: "first", price: 1),
            StubPriceSource(id: "second", shouldThrow: true)
        ])

        var token = testToken
        token.priceSourceId = "second"
        let price = try await service.resolvedPrice(token, rpcURL: testRPCURL)

        #expect(price.usdPrice == 1)
        #expect(price.sourceId == "first")
    }

    @Test func cetusDoesNotAttemptAQuoteOutsideSuiMainnet() async throws {
        let source = CetusPriceSource(clientProvider: BlockchainClientProvider())

        let price = try await source.usdPrice(testToken, rpcURL: testRPCURL)

        #expect(price == nil)
    }

    @Test func coinGeckoQuotesEverySupportedMainnetNativeAsset() async throws {
        let tokens = Blockchain.allMainnets.filter { !$0.isCustomEVM }.map {
            Token(address: nil, blockchain: $0, tokenInfo: $0.nativeToken)
        }

        let results = await withOwnRequestPool {
            await CoinGeckoStubURLProtocol.make().source().resolvedPrices(tokens)
        }

        #expect(try results.map { try $0.get()?.usdPrice } == tokens.map { _ in 1 })
    }

    @Test func coinGeckoUsesTheContractPriceEndpointForTokens() async throws {
        let stub = CoinGeckoStubURLProtocol.make()
        let address = "0xABC def"
        let token = Token(
            address: address,
            blockchain: .evm(.ethereum(.mainnet)),
            coinGeckoId: nil,
            decimalsCount: 18,
            imageURL: nil,
            isHidden: false,
            isIncludedInBalance: true,
            isNativeToken: false,
            name: "Token",
            symbol: "TOK",
            usdPrice: nil
        )

        let price = try await withOwnRequestPool { try await stub.source().usdPrice(token, rpcURL: testRPCURL) }

        #expect(price == 1)
        #expect(stub.paths == ["simple/token_price/ethereum"])
        #expect(stub.requests.first?.value(forHTTPHeaderField: "x-cg-demo-api-key") == "demo-key")
    }

    @Test func coinGeckoBatchesAssetsIntoOneRequestPerPlatform() async throws {
        let stub = CoinGeckoStubURLProtocol.make()

        func erc20(_ address: String) -> Token {
            Token(
                address: address,
                blockchain: .evm(.ethereum(.mainnet)),
                coinGeckoId: nil,
                decimalsCount: 18,
                imageURL: nil,
                isHidden: false,
                isIncludedInBalance: true,
                isNativeToken: false,
                name: address,
                symbol: address,
                usdPrice: nil
            )
        }

        let tokens = [
            Token(
                address: nil,
                blockchain: .evm(.ethereum(.mainnet)),
                tokenInfo: Blockchain.evm(.ethereum(.mainnet)).nativeToken
            ),
            Token(address: nil, blockchain: .sui(.mainnet), tokenInfo: Blockchain.sui(.mainnet).nativeToken),
            erc20("0xA"),
            erc20("0xB"),
            erc20("0xC")
        ]

        let results = await withOwnRequestPool { await stub.source().resolvedPrices(tokens) }

        #expect(try results.map { try $0.get()?.usdPrice } == Array(repeating: 1, count: tokens.count))
        #expect(stub.requests.count == 2)
        #expect(stub.source().requestCount(for: tokens) == 2)
    }

    @Test func coinGeckoQuotesTokensOnEverySupportedMainnet() async throws {
        for blockchain in Blockchain.allMainnets {
            guard blockchain != .bitcoin(.mainnet), !blockchain.isCustomEVM else {
                continue
            }

            let token = Token(
                address: "token-address",
                blockchain: blockchain,
                coinGeckoId: nil,
                decimalsCount: 6,
                imageURL: nil,
                isHidden: false,
                isIncludedInBalance: true,
                isNativeToken: false,
                name: "Token",
                symbol: "TOK",
                usdPrice: nil
            )

            // Its own server each: one request per platform would otherwise wait for CoinGecko's rate.
            let source = CoinGeckoStubURLProtocol.make().source()
            let price = try await withOwnRequestPool { try await source.usdPrice(token, rpcURL: testRPCURL) }
            #expect(price == 1)
        }
    }

    @Test func coinGeckoSkipsTestnetsAndUnlistedAssets() async throws {
        let source = CoinGeckoStubURLProtocol.make().source()
        let testnetToken = Token(address: nil, blockchain: .solana(.devnet), tokenInfo: .solana)

        #expect(try await source.usdPrice(testnetToken, rpcURL: testRPCURL) == nil)
        let mainnetToken = Token(address: nil, blockchain: .bitcoin(.mainnet), tokenInfo: .bitcoin)
        let unlistedSource = CoinGeckoStubURLProtocol.make { _ in false }.source()

        await #expect(throws: NoQuote.self) {
            try await withOwnRequestPool { try await unlistedSource.usdPrice(mainnetToken, rpcURL: testRPCURL) }
        }
    }

    @Test func coinGeckoRejectsInvalidPrices() async {
        let source = CoinGeckoStubURLProtocol.make(response: #"{"bitcoin":{"usd":0}}"#).source()
        let token = Token(address: nil, blockchain: .bitcoin(.mainnet), tokenInfo: .bitcoin)

        await #expect(throws: ReefrError.self) {
            try await withOwnRequestPool { try await source.usdPrice(token, rpcURL: testRPCURL) }
        }
    }
}

private struct StubPriceSource: PriceSource {
    let id: String
    let error: (any Swift.Error)?
    let value: Decimal?

    init(id: String = "stub", error: (any Swift.Error)? = nil, shouldThrow: Bool = false, price: Decimal? = nil) {
        self.id = id
        self.error = error ?? (shouldThrow ? StubError.failed : nil)
        value = price
    }

    func usdPrice(_ token: Token, rpcURL: URL) async throws -> Decimal? {
        if let error {
            throw error
        }

        return value
    }
}

private enum StubError: Swift.Error {
    case failed
}

private let testToken = Token(
    address: nil,
    blockchain: .sui(.testnet),
    tokenInfo: .sui
)

private let testRPCURL = Blockchain.sui(.testnet).rpcURL
