#!/usr/bin/env swift

// Builds Resources/Networks.xcassets and Resources/Tokens.xcassets from @web3icons/core
// (version pinned in web3icons/package.json). Browse ids/symbols at https://web3icons.io
// Usage: Scripts/make_icons.swift

import Foundation

/// `<network-id>[=<name>]` → `<name>Network16` (magenta template).
let networks = [
    "aptos",
    "arbitrum-one=arbitrum",
    "avalanche",
    "base",
    "binance-smart-chain=bsc",
    "bitcoin",
    "cardano",
    "ethereum",
    "hyper-evm=hyperEVM",
    "mantle",
    "monad",
    "optimism",
    "polygon",
    "robinhood",
    "solana",
    "sui",
    "ton",
    "tron",
    "unichain"
]

/// `<SYMBOL>[=network:<network-id>[:fit]]` → `<symbol>Token16` (color, circular).
/// `network:` takes the network's icon when the token has none, or when the ticker's icon is another
/// project's (web3icons' APT and ARB are not Aptos / Arbitrum).
/// `:fit` shrinks a square logo onto a white circle so it fits entirely inside (BASE).
let tokens = [
    "ADA",
    "APT=network:aptos",
    "ARB=network:arbitrum-one",
    "AVAX",
    "BASE=network:base:fit",
    "BNB",
    "BTC",
    "ETH",
    "GRAM",
    "HOOD=network:robinhood",
    "HYPE=network:hyper-evm",
    "MNT",
    "MON=network:monad",
    "OP",
    "POL",
    "SOL",
    "SUI",
    "TRX",
    "UNI",
    "USDC",
    "USDT"
]

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("error: \(message)\n".utf8))
    exit(1)
}

/// Runs `arguments` in `directory` with `environment` added, exiting if the command fails.
func run(_ arguments: String..., in directory: URL, environment: [String: String] = [:]) {
    let process = Process()

    process.arguments = arguments
    process.currentDirectoryURL = directory
    process.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 }
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")

    do {
        try process.run()
    } catch {
        fail("can't run \(arguments[0]): \(error)")
    }

    process.waitUntilExit()

    guard process.terminationStatus == 0 else {
        fail("\(arguments.joined(separator: " ")) exited with \(process.terminationStatus)")
    }
}

let scriptsUrl = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let web3iconsUrl = scriptsUrl.appendingPathComponent("web3icons")
let resourcesPath = scriptsUrl.deletingLastPathComponent().appendingPathComponent("Resources").path

run("npm", "ci", "--silent", "--ignore-scripts", "--no-audit", "--no-fund", in: web3iconsUrl)

run(
    "node",
    "build.mjs",
    resourcesPath,
    in: web3iconsUrl,
    environment: [
        "NETWORKS": networks.joined(separator: "\n"),
        "TOKENS": tokens.joined(separator: "\n")
    ]
)
