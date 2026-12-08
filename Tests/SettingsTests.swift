import Foundation
import Testing
import WalletKit
@testable import ReefrWallet

struct SettingsTests {
    @Test func blockfrostURLComesBeforeTheProjectId() {
        let cardanoKeys = APIKeySetting.all(for: .cardano(.preprod)).map(\.defaultsKey)
        #expect(cardanoKeys == ["BlockfrostPreprodURL", "BlockfrostPreprodProjectID"])
        #expect(APIKeySetting.all(for: .tron(.mainnet)).map(\.defaultsKey) == ["TronGridAPIKey"])
        #expect(APIKeySetting.all(for: .solana(.mainnet)).isEmpty)
    }

    @Test func cardanoUsesTheConfiguredBlockfrostURL() throws {
        let defaults = UserDefaults.standard
        let key = try #require(Blockchain.cardano(.mainnet).blockfrostURLDefaultsKey)
        let saved = defaults.string(forKey: key)
        defer { defaults.set(saved, forKey: key) }

        defaults.removeObject(forKey: key)
        #expect(Blockchain.cardano(.mainnet).configuredRPCURL == Blockchain.cardano(.mainnet).rpcURL)

        defaults.set("https://cardano.example.com/api/v0", forKey: key)
        #expect(Blockchain.cardano(.mainnet).configuredRPCURL.absoluteString == "https://cardano.example.com/api/v0")
        #expect(Blockchain.solana(.mainnet).configuredRPCURL == Blockchain.solana(.mainnet).rpcURL)
    }

    @Test func listsMainnetsAndOtherNetworksWithAccounts() {
        let list = Blockchain.settingsList(accountChains: [
            .cardano(.preprod),
            .evm(.custom(8_217)),
            .evm(.ethereum(.mainnet))
        ])

        #expect(list.contains(.cardano(.preprod)))
        #expect(list.contains(.evm(.custom(8_217))))
        #expect(!list.contains(.evm(.custom(1))))
        #expect(!list.contains(.evm(.ethereum(.sepolia))))
        #expect(list.filter { $0 == .evm(.ethereum(.mainnet)) }.count == 1)
        #expect(Blockchain.allMainnets.filter { !$0.isCustomEVM }.allSatisfy(list.contains))
        #expect(list == list.sorted())
    }

    @Test func namesNetworks() {
        #expect(Blockchain.cardano(.preprod).settingsNetworkName == "Preprod testnet")
        #expect(Blockchain.evm(.ethereum(.mainnet)).settingsNetworkName == "Mainnet")
        #expect(Blockchain.evm(.custom(8_217)).settingsNetworkName == "Chain ID 8217")
        #expect(Blockchain.tron(.testnet).settingsNetworkName == "Nile testnet")
        #expect(Blockchain.solana(.testnet).settingsNetworkName == "Testnet")
    }

    @Test func explorerOptionsLeadWithTheChainsScanner() {
        #expect(BlockExplorer.options(for: .evm(.ethereum(.mainnet))) == [.etherscan, .blockscout])
        #expect(BlockExplorer.options(for: .bitcoin(.mainnet)) == [.mempool, .blockstream])
        #expect(BlockExplorer.options(for: .bitcoin(.regtest)).isEmpty)
        #expect(BlockExplorer.options(for: .evm(.custom(8_217))).isEmpty)
    }

    @Test func explorerURLsFollowTheNetwork() {
        #expect(
            BlockExplorer.solscan.transactionURL("sig", on: .solana(.devnet))?.absoluteString
                == "https://solscan.io/tx/sig?cluster=devnet"
        )
        #expect(
            BlockExplorer.cardanoscan.transactionURL("abc", on: .cardano(.preprod))?.absoluteString
                == "https://preprod.cardanoscan.io/transaction/abc"
        )
        #expect(
            BlockExplorer.basescan.transactionURL("0x1", on: .evm(.base(.sepolia)))?.absoluteString
                == "https://sepolia.basescan.org/tx/0x1"
        )
        #expect(BlockExplorer.etherscan.transactionURL("0x1", on: .evm(.base(.mainnet))) == nil)
    }

    @Test func preferredExplorerFallsBackToTheDefault() throws {
        let defaults = try #require(UserDefaults(suiteName: "SettingsTests.\(UUID().uuidString)"))
        let ethereum = Blockchain.evm(.ethereum(.mainnet))
        let key = BlockExplorer.defaultsKey(for: ethereum)

        #expect(BlockExplorer.preferred(for: ethereum, defaults: defaults) == .etherscan)

        defaults.set(BlockExplorer.blockscout.rawValue, forKey: key)
        #expect(BlockExplorer.preferred(for: ethereum, defaults: defaults) == .blockscout)

        defaults.set(BlockExplorer.solscan.rawValue, forKey: key)
        #expect(BlockExplorer.preferred(for: ethereum, defaults: defaults) == .etherscan)
    }
}
