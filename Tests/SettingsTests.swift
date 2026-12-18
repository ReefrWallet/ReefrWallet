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

    @Test func listsBlockchainsAndOtherEVMWithAccounts() {
        let list = Blockchain.settingsList(accountChains: [.cardano(.preprod), .evm(.ethereum(.mainnet))])
        #expect(!list.contains { $0.isCustomEVM })
        #expect(!list.contains(.cardano(.preprod)))
        #expect(Blockchain.allMainnets.filter { !$0.isCustomEVM }.allSatisfy(list.contains))
        let names = list.map(\.name)
        let sortedNames = names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        #expect(names == sortedNames)

        let withCustom = Blockchain.settingsList(accountChains: [.evm(.custom(8_217))])
        #expect(withCustom.last == .evm(.custom(1)))
        #expect(!withCustom.contains(.evm(.custom(8_217))))
    }

    @Test func groupsNetworksUnderTheirBlockchain() {
        #expect(Blockchain.cardano(.preprod).settingsFamily == .cardano(.mainnet))
        #expect(Blockchain.evm(.base(.sepolia)).settingsFamily == .evm(.base(.mainnet)))
        #expect(Blockchain.evm(.avalanche(.fuji)).settingsFamily == .evm(.avalanche(.mainnet)))
        #expect(Blockchain.evm(.custom(8_217)).settingsFamily == .evm(.custom(1)))

        let accountChains: Set<Blockchain> = [.evm(.custom(8_217)), .evm(.custom(100)), .bitcoin(.mainnet)]
        #expect(
            Blockchain.bitcoin(.mainnet).settingsNetworks(accountChains: accountChains)
                == BitcoinNetwork.allNetworks
        )

        #expect(
            Blockchain.evm(.custom(1)).settingsNetworks(accountChains: accountChains)
                == [.evm(.custom(100)), .evm(.custom(8_217))]
        )
    }

    @Test func namesNetworks() {
        #expect(Blockchain.cardano(.preprod).settingsNetworkName == "Preprod")
        #expect(Blockchain.evm(.ethereum(.mainnet)).settingsNetworkName == "Mainnet")
        #expect(Blockchain.evm(.custom(8_217)).settingsNetworkName == "Chain ID 8217")
        #expect(Blockchain.tron(.testnet).settingsNetworkName == "Nile")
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
