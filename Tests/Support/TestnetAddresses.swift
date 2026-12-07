import Foundation
import WalletKit

/// Addresses of `REEFR_TESTNET_MNEMONIC`, or of the local node mnemonic where it's unset, so tests never name a
/// personal wallet.
enum TestnetAddresses {
    static var mnemonic: String {
        ProcessInfo.processInfo.environment["REEFR_TESTNET_MNEMONIC"] ?? localNodeMnemonic
    }

    static func evm(_ index: Int = 0) throws -> String {
        let path = "m/44'/60'/0'/0/\(index)"
        return try EthereumPKeySigner(
            privateKey: derivedPrivateKey(mnemonic: mnemonic, path: path, curve: .secp256k1),
            derivationPath: DerivationPath(string: path)
        )
        .address()
        .string
    }

    static func solana(_ index: Int = 0) throws -> String {
        let path = "m/44'/501'/\(index)'/0'"
        return try SolanaPKeySigner(
            privateKey: derivedPrivateKey(mnemonic: mnemonic, path: path, curve: .ed25519),
            derivationPath: DerivationPath(string: path)
        )
        .address()
        .string
    }
}
