//
//  UniswapV3Plugin.swift
//  Reefr Wallet
//
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import BigInt
import Foundation
import os
import WalletKit

/// Uniswap V3 LP positions from the account's position-manager NFTs. See ADR-075.
struct UniswapV3Plugin: DefiPlugin {
    static let kind = DefiPluginKind.uniswapV3
    /// History log queries per run.
    static let historyBudget = 20
    /// The revert message of `ownerOf` for a burned or never-minted token (OpenZeppelin 3.4).
    static let nonexistentTokenReason = "ERC721: owner query for nonexistent token"
    /// NFT scans older than this are refreshed before the next run reads them.
    static let nftScanMaxAge: TimeInterval = 5 * 60
    /// The confirmation depth used as the safe block where `finalized` isn't supported.
    static let safeDepth: UInt64 = 64

    let account: Account

    private let databaseService: DatabaseService
    private let deployments: [UInt64: UniswapV3Deployment]
    private let readerFactory: @Sendable (Account) throws -> any DefiEVMReader
    private let requestNFTRefresh: @Sendable (Account) -> Void
    private let runs = DefiRunCounter()
    private let tokenSource: any UniswapV3TokenSource

    init(account: Account) {
        self.init(account: account, databaseService: DI.injectOrFail(DatabaseService.self))
    }

    init(
        account: Account,
        databaseService: DatabaseService,
        deployments: [UInt64: UniswapV3Deployment] = UniswapV3Deployment.all,
        readerFactory: (@Sendable (Account) throws -> any DefiEVMReader)? = nil,
        requestNFTRefresh: (@Sendable (Account) -> Void)? = nil,
        tokenSource: any UniswapV3TokenSource = LiveUniswapV3TokenSource()
    ) {
        self.account = account
        self.databaseService = databaseService
        self.deployments = deployments
        self.readerFactory = readerFactory ?? { account in
            try IndexedLogsDefiEVMReader.live(account: account)
        }

        self.requestNFTRefresh = requestNFTRefresh ?? { account in
            DI.injectOrFail(NFTService.self).enqueueRefresh(account)
        }

        self.tokenSource = tokenSource
    }

    static func isSupported(_ blockchain: Blockchain) -> Bool {
        UniswapV3Deployment.deployment(for: blockchain) != nil
    }

    // MARK: - Refresh

    /// Keeps the NFT scan fresh, then values the account's position NFTs once a scan has completed.
    func refresh() async throws {
        let scanStates = try await databaseService.fetchNFTScanStates(account: account)

        if isScanStale(scanStates, now: .now) {
            requestNFTRefresh(account)
        }

        guard scanStates.values.contains(where: { $0.isSnapshotSource && $0.lastCompleteScanAt != nil }) else {
            return
        }

        let outcomes = try await outcomes(
            nfts: databaseService.fetchNFTs(account: account),
            mints: databaseService.fetchNFTMints(account: account),
            previous: databaseService.fetchDefiPositions(account: account, kind: Self.kind),
            budget: DefiRequestBudget(Self.historyBudget),
            rotation: runs.next()
        )

        try await databaseService.saveDefiOutcomes(account: account, kind: Self.kind, outcomes)
    }

    /// Whether the scan this account's positions come from is missing or old. Override
    /// accounts follow their node's own scan, so a fallback to an indexer still retries it.
    func isScanStale(_ scanStates: [NFTSourceId: NFTScanState], now: Date) -> Bool {
        let source = account.rpcURLOverride != nil
            ? NFTSourceId.node
            : scanStates.first(where: \.value.isSnapshotSource)?.key ?? .blockscout

        guard let scannedAt = scanStates[source]?.lastCompleteScanAt else {
            return true
        }

        return now.timeIntervalSince(scannedAt) >= Self.nftScanMaxAge
    }

    /// One outcome per stored or owned position: valued, removed or failed. Rows held by a
    /// custodian belong to its plugin and are left alone.
    /// - Parameter rotation: Where the run starts handing out `budget`.
    func outcomes(
        nfts: [NFT],
        mints: [String: NFTMint],
        previous: [DefiPosition],
        budget: DefiRequestBudget,
        rotation: Int
    ) async throws -> [DefiPositionOutcome] {
        guard case let .evm(chain) = account.blockchain, let deployment = deployments[chain.chainId] else {
            return []
        }

        let reader = try readerFactory(account)
        let blocks = try await Self.pin(reader)
        let previous = Self.payloads(previous)
        let candidates = positionNFTs(nfts, deployment: deployment, chainId: chain.chainId)
        let gone = previous.keys.filter { key in !candidates.contains { $0.key == key } }
        let context = Run(
            account: account,
            blocks: blocks,
            budget: budget,
            chainId: chain.chainId,
            deployment: deployment,
            reader: reader,
            tokenSource: tokenSource
        )

        let valued = try await Self.value(
            candidates,
            owner: account.address,
            custodian: nil,
            run: context,
            previous: previous,
            mints: mints,
            rotation: rotation
        )

        try await Self.verifyCanonical(blocks.pinned, reader: reader)

        // A stale NFT scan may still list a position a custodian now holds.
        return (gone.map { DefiPositionOutcome.removed(key: $0) } + valued).filter { outcome in
            guard case let .removed(key) = outcome else {
                return true
            }

            return previous[key]?.custodian == nil
        }
    }
}

// MARK: - Shared pipeline

/// Reads and values Uniswap V3 positions held by any owner; also used by custodian plugins. See ADR-077.
extension UniswapV3Plugin {
    /// A run's pinned reads: everything valued in one run shares these.
    struct Run {
        let account: Account
        let blocks: Blocks
        let budget: DefiRequestBudget
        let chainId: UInt64
        let deployment: UniswapV3Deployment
        let reader: any DefiEVMReader
        let tokenSource: any UniswapV3TokenSource
    }

    struct Blocks {
        let pinned: BlockRef
        let safe: BlockRef
    }

    /// The latest block to pin every read to, and the safe block history settles at.
    static func pin(_ reader: any DefiEVMReader) async throws -> Blocks {
        guard let pinned = try await reader.block(.latest) else {
            throw BlockchainClientError.decodingFailed(reason: "no latest block")
        }

        return try await Blocks(pinned: pinned, safe: safeBlock(reader: reader, pinned: pinned))
    }

    /// Every read was pinned to this block; a reorg during the run voids them all.
    static func verifyCanonical(_ pinned: BlockRef, reader: any DefiEVMReader) async throws {
        guard try await reader.block(.number(pinned.number))?.hash == pinned.hash else {
            throw BlockchainClientError.decodingFailed(reason: "block \(pinned.number) reorganized during the run")
        }
    }

    /// Outcomes for `candidates` held by `owner`: valued, removed (not held, empty) or failed.
    static func value(
        _ candidates: [Candidate],
        owner: String,
        custodian: UniswapV3Position.Custodian?,
        run: Run,
        previous: [String: UniswapV3Position],
        mints: [String: NFTMint],
        rotation: Int
    ) async throws -> [DefiPositionOutcome] {
        let pinned = run.blocks.pinned
        let states = try await readStates(
            candidates,
            owner: owner,
            deployment: run.deployment,
            reader: run.reader,
            at: pinned
        )

        var outcomes: [DefiPositionOutcome] = []
        let live = classify(candidates, states: states, chainId: run.chainId, outcomes: &outcomes)
        let tokens = await run.tokenSource.tokens(tokenAddresses(live), account: run.account, now: pinned.timestamp)
        let scanner = UniswapV3HistoryScanner(
            blocks: BlockCache(reader: run.reader, known: [pinned, run.blocks.safe]),
            budget: run.budget,
            chunks: ChunkSizer(run.reader.preferredLogRange),
            deployment: run.deployment,
            pinned: pinned,
            reader: run.reader,
            safe: run.blocks.safe
        )

        for position in rotated(live, by: rotation) {
            try await outcomes.append(
                valuate(
                    position,
                    tokens: tokens,
                    mints: mints,
                    scanner: scanner,
                    previous: previous,
                    custodian: custodian
                )
            )
        }

        return outcomes
    }

    /// Stored payloads of kind `uniswapV3` by key.
    static func payloads(_ positions: [DefiPosition]) -> [String: UniswapV3Position] {
        positions.reduce(into: [:]) { result, position in
            guard position.kind == kind else {
                return
            }

            result[position.key] = try? position.payload.decoded() as UniswapV3Position
        }
    }

    /// The record key of a position.
    static func key(chainId: UInt64, tokenId: BigUInt) -> String {
        "\(chainId):\(tokenId)"
    }
}

// MARK: - Run helpers

extension UniswapV3Plugin {
    /// Live positions to value; removed and unreadable ones go straight to `outcomes`.
    private static func classify(
        _ candidates: [Candidate],
        states: [String: ReadResult],
        chainId: UInt64,
        outcomes: inout [DefiPositionOutcome]
    ) -> [LivePosition] {
        var live: [LivePosition] = []

        for candidate in candidates {
            switch states[candidate.key] {
            case let .live(state):
                live.append(LivePosition(candidate: candidate, chainId: chainId, state: state))

            case .removed:
                outcomes.append(.removed(key: candidate.key))

            case .failed, nil:
                outcomes.append(.failed(key: candidate.key))
            }
        }

        return live
    }

    /// Scans a live position's history and builds its outcome.
    private static func valuate(
        _ position: LivePosition,
        tokens: [String: UniswapV3Position.Token],
        mints: [String: NFTMint],
        scanner: UniswapV3HistoryScanner,
        previous: [String: UniswapV3Position],
        custodian: UniswapV3Position.Custodian?
    ) async throws -> DefiPositionOutcome {
        let key = position.candidate.key

        guard let token0 = tokens[position.state.token0.string.lowercased()],
              let token1 = tokens[position.state.token1.string.lowercased()]
        else {
            return .failed(key: key)
        }

        let previousHistory = previous[key]?.history ?? .empty
        let history: UniswapV3HistoryScanner.Result

        do {
            history = try await scanner.scan(
                tokenId: position.candidate.tokenId,
                previous: previousHistory,
                ledgerMint: mints[position.candidate.nftKey],
                searchFloor: searchFloor(
                    below: position.candidate.tokenId,
                    previous: previous,
                    blocks: scanner.blocks
                )
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            Logger.defi.warning("Uniswap V3 #\(position.candidate.tokenId, privacy: .public) history: \(String(describing: error), privacy: .public)")
            history = .init(mint: nil, persisted: previousHistory, state: .unavailable, totals: nil)
        }

        return outcome(
            key: key,
            chainId: position.chainId,
            position: position,
            history: history,
            tokens: (token0, token1),
            pinned: scanner.pinned,
            previous: previous[key],
            custodian: custodian
        )
    }

    private static func tokenAddresses(_ live: [LivePosition]) -> [EthereumAddress] {
        var addresses: [String: EthereumAddress] = [:]

        for position in live {
            addresses[position.state.token0.string.lowercased()] = position.state.token0
            addresses[position.state.token1.string.lowercased()] = position.state.token1
        }

        return Array(addresses.values)
    }

    func positionNFTs(_ nfts: [NFT], deployment: UniswapV3Deployment, chainId: UInt64) -> [Candidate] {
        let manager = deployment.positionManager.string.lowercased()

        return nfts.compactMap { nft in
            guard nft.reference.standard == .erc721,
                  nft.reference.collection.lowercased() == manager,
                  let tokenId = BigUInt(nft.reference.tokenId, radix: 10)
            else {
                return nil
            }

            return Candidate(key: Self.key(chainId: chainId, tokenId: tokenId), nftKey: nft.id, tokenId: tokenId)
        }
    }

    private static func safeBlock(reader: any DefiEVMReader, pinned: BlockRef) async throws -> BlockRef {
        if let finalized = try await reader.block(.finalized), finalized.number <= pinned.number {
            return finalized
        }

        let number = pinned.number > Self.safeDepth ? pinned.number - Self.safeDepth : 0

        guard let block = try await reader.block(.number(number)) else {
            throw BlockchainClientError.decodingFailed(reason: "no block \(number)")
        }

        return block
    }

    /// The newest still-canonical persisted mint of a lower token id.
    private static func searchFloor(
        below tokenId: BigUInt,
        previous: [String: UniswapV3Position],
        blocks: BlockCache
    ) async -> UInt64? {
        let mints = previous.values
            .filter { BigUInt($0.tokenId) ?? 0 < tokenId }
            .compactMap(\.history.mint)
            .sorted { $0.number > $1.number }

        for mint in mints where await (try? blocks.isCanonical(mint)) == true {
            return mint.number
        }

        return nil
    }

    static func rotated<Element>(_ elements: [Element], by rotation: Int) -> [Element] {
        guard !elements.isEmpty else {
            return elements
        }

        let offset = ((rotation % elements.count) + elements.count) % elements.count
        return Array(elements[offset...] + elements[..<offset])
    }
}
