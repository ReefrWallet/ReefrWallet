import Foundation
import SwiftData
import Testing
import WalletKit
@testable import ReefrWallet

@Suite(.timeLimit(.minutes(1)))
struct SavedAddressTests {
    private let mainnet = Blockchain.evm(.ethereum(.mainnet))
    private let sepolia = Blockchain.evm(.ethereum(.sepolia))

    @Test
    func recordsBelongToTheirBlockchain() async throws {
        let service = try makeDatabaseService()

        try await service.insertSavedAddress(
            address: "0x2814D6c6A05C35F987D4e4A9A59062ab41EC5502",
            blockchain: mainnet,
            comment: "",
            title: "Treasury"
        )

        try await service.insertSavedAddress(
            address: "0x6c8308481c46386BA220a0d0d11cc75D8C91B24F",
            blockchain: mainnet,
            comment: "Shared expenses",
            title: "Alex Morgan"
        )

        try await service.insertSavedAddress(
            address: "0x6c8308481c46386BA220a0d0d11cc75D8C91B24F",
            blockchain: sepolia,
            comment: "",
            title: "Alex Testnet"
        )

        let mainnetRecords = try await service.fetchSavedAddresses(blockchain: mainnet)
        #expect(mainnetRecords.map(\.title) == ["Alex Morgan", "Treasury"])
        #expect(mainnetRecords.first?.comment == "Shared expenses")
        #expect(try await service.fetchSavedAddresses(blockchain: sepolia).map(\.title) == ["Alex Testnet"])
    }

    @Test
    func duplicateAddressOnTheSameBlockchainIsRejected() async throws {
        let service = try makeDatabaseService()

        try await service.insertSavedAddress(
            address: "0x6c8308481c46386BA220a0d0d11cc75D8C91B24F",
            blockchain: mainnet,
            comment: "",
            title: "Alex"
        )

        await #expect(throws: ReefrError.alreadyExists) {
            try await service.insertSavedAddress(
                address: "0x6c8308481c46386ba220a0d0d11cc75d8c91b24f",
                blockchain: mainnet,
                comment: "",
                title: "Alex again"
            )
        }
    }

    @Test
    func deletedRecordsDisappear() async throws {
        let service = try makeDatabaseService()

        let id = try await service.insertSavedAddress(
            address: "0x2814D6c6A05C35F987D4e4A9A59062ab41EC5502",
            blockchain: mainnet,
            comment: "",
            title: "Treasury"
        )

        try await service.deleteSavedAddresses(ids: [id])

        #expect(try await service.fetchSavedAddresses(blockchain: mainnet).isEmpty)
    }

    @Test
    func recordsUseTheExistingBlockchainRow() async throws {
        let service = try makeDatabaseService()
        let blockchainId = try await service.insertBlockchain(mainnet)

        try await service.insertSavedAddress(
            address: "0x2814D6c6A05C35F987D4e4A9A59062ab41EC5502",
            blockchain: mainnet,
            comment: "",
            title: "Treasury"
        )

        await #expect(throws: ReefrError.alreadyExists) {
            try await service.insertBlockchain(mainnet)
        }

        #expect(try await service.savedAddressBlockchainIds(blockchain: mainnet) == [blockchainId])
    }

    @Test
    func hexAddressesCompareCaseInsensitively() {
        #expect(mainnet.isSameAddress("0xABCDEF", "0xabcdef"))
        #expect(!Blockchain.tron(.mainnet).isSameAddress("TAbc", "Tabc"))
    }
}

private extension DatabaseService {
    func savedAddressBlockchainIds(blockchain: Blockchain) throws -> [PersistentIdentifier] {
        let serialized = try blockchain.asJSONString()

        let predicate = #Predicate<SavedAddressModel> { $0.blockchain?.serialized == serialized }

        return try modelContext
            .fetch(FetchDescriptor(predicate: predicate))
            .compactMap { $0.blockchain?.persistentModelID }
    }
}
