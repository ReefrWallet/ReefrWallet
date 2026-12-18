import Foundation
import WalletKit
@testable import ReefrWallet

extension KeyStore {
    /// Seed of a test key store, whose entropy is unsealed (`PassthroughKeyVault`).
    func plainSeed() throws -> Data {
        guard let sealedEntropy else {
            throw ReefrError.invalidData
        }

        return try Mnemonic.fromEntropy(sealedEntropy, wordlist: mnemonicWordlist ?? .english).toSeed().exportRaw()
    }
}
