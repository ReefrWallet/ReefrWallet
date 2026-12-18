//
//  WalletApp.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 13.12.25.
//  Copyright © 2025 Reefr Wallet. All rights reserved.
//

import os
import SwiftData
import SwiftUI
import WalletKit

@main struct WalletApp: App {
    var databaseService: DatabaseService!
    var transactionSyncService: TransactionSyncService!
    #if os(macOS)
    let updater = AppUpdater()
    #endif
    #if DEBUG
    var accountService: AccountService!
    var keyStoreService: KeyStoreService!
    #endif

    init() {
        #if DEBUG
        processPreStartupOptions()
        #endif
        databaseService = DI.injectOrFail(DatabaseService.self)
        transactionSyncService = DI.injectOrFail(TransactionSyncService.self)
        #if DEBUG
        accountService = DI.injectOrFail(AccountService.self)
        keyStoreService = DI.injectOrFail(KeyStoreService.self)
        let accountService = accountService!
        let keyStoreService = keyStoreService!
        #endif
        let persistedDatabaseService = databaseService!
        let syncService = transactionSyncService!
        let tokenIdentityScheduler = DI.injectOrFail(TokenIdentityScheduler.self)
        let defiScheduler = DI.injectOrFail(DefiScheduler.self)
        let tokenPriceScheduler = DI.injectOrFail(TokenPriceScheduler.self)

        // Not tied to a window: dApps must reach the app while none is open.
        let walletConnect = DI.injectOrFail(WalletConnectService.self)
        #if os(macOS)
        walletConnect.onPrompt = { MainWindow.showIfClosed() }
        #endif
        walletConnect.start()

        Task {
            #if DEBUG
            await Self.processPostStartupOptions(
                accountService: accountService,
                databaseService: persistedDatabaseService,
                keyStoreService: keyStoreService
            )

            if !Self.commandLineFlag("--disable-price-updates") {
                await tokenIdentityScheduler.start()
                await tokenPriceScheduler.start()
            }

            guard !Self.commandLineFlag("--disable-transaction-sync") else {
                return
            }
            #else
            await tokenIdentityScheduler.start()
            await tokenPriceScheduler.start()
            #endif

            await defiScheduler.start()
            await syncService.startAll()
            await AccountRefresh.enqueueAllApprovals()
        }
    }

    static let defaultBrowserURL = URL(string: "https://app.uniswap.org")!

    /// A local dapp URL to auto-open the browser to, for UI tests —
    /// `--dapp-url`, DEBUG-only like every other launch-argument override.
    static var dappURL: URL? {
        #if DEBUG
        commandLineURL(after: "--dapp-url")
        #else
        nil
        #endif
    }

    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        #if os(macOS)
        // A single main window: each would show its own copy of every WalletConnect prompt.
        Window(Text(.appName), id: MainWindow.id) {
            MainView()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                KeyStoreSession.endAll()
            }
        }
        .commandsRemoved()
        .defaultLaunchBehavior(.presented)
        .defaultSize(width: 1_280, height: 800)
        // Restored state could leave it closed at launch (e.g. state saved by older builds).
        .restorationBehavior(.disabled)
        .modelContainer(databaseService.modelContainer)

        WindowGroup("Browser", id: "browser", for: BrowserWindowTarget.self) { $target in
            let initialURL = target?.url ?? Self.dappURL ?? Self.defaultBrowserURL
            BrowserView(initialURL: initialURL, namespace: target?.namespace.flatMap(DappNamespace.init(rawValue:)))
                .accessibilityIdentifier("browser-window")
        }
        .defaultSize(width: 1_100, height: 700)
        .handlesExternalEvents(matching: [])
        .restorationBehavior(.disabled)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
        .modelContainer(databaseService.modelContainer)

        Settings {
            SettingsView()
                .environment(updater)
        }
        .commands {
            CommandGroup(after: .appInfo) {
                CheckForUpdatesButton(updater: updater)
            }
        }
        .windowResizability(.contentMinSize)
        .modelContainer(databaseService.modelContainer)
        #else
        WindowGroup {
            MainView()
        }
        .commandsRemoved()
        .modelContainer(databaseService.modelContainer)
        #endif
    }
}

#if DEBUG

private extension WalletApp {
    // swiftlint:disable:next function_body_length
    static func processPostStartupOptions(
        accountService: AccountService,
        databaseService: DatabaseService,
        keyStoreService: KeyStoreService
    ) async {
        do {
            if commandLineFlag("--drop-accounts") {
                Logger.app.info("Deleting all accounts.")
                try await databaseService.deleteAllAccounts()
            }

            if commandLineFlag("--drop-transactions") {
                Logger.app.info("Deleting all transactions and sync state.")
                try await databaseService.deleteAllTransactions()
            }

            if commandLineFlag("--drop-tokens") {
                Logger.app.info("Deleting all tokens and balances.")
                try await databaseService.deleteAllTokens()
            } else if commandLineFlag("--drop-balances") {
                Logger.app.info("Deleting all balances.")
                try await databaseService.deleteAllBalances()
            }
        } catch {
            Logger.app.error("\(String(describing: error), privacy: .public)")
        }

        if let seedPhrase = commandLineValue(after: "--mnemonic") {
            Logger.app.info("Using seed phrase from command-line arguments.")

            do {
                let mnemonic = try Mnemonic.fromPhrase(seedPhrase)

                let keyStore = try await keyStoreService.addLocalKey(mnemonic)

                Logger.app.info("Initialized testing key store.")

                let accountConfigurations: [TestAccountConfiguration] = [
                    TestAccountConfiguration(
                        blockchain: .aptos(.testnet),
                        rpcURL: commandLineURL(after: "--aptos-rpc-url"),
                        creationFlag: "--create-aptos-accounts"
                    ),
                    TestAccountConfiguration(
                        blockchain: .bitcoin(.regtest),
                        rpcURL: commandLineURL(after: "--bitcoin-rpc-url"),
                        bitcoinBackend: .esplora,
                        bitcoinScriptType: .p2wpkh,
                        creationFlag: "--create-bitcoin-accounts"
                    ),
                    TestAccountConfiguration(
                        blockchain: .evm(.ethereum(.sepolia)),
                        rpcURL: commandLineURL(after: "--evm-rpc-url"),
                        creationFlag: "--create-evm-accounts"
                    ),
                    TestAccountConfiguration(
                        blockchain: .evm(.ethereum(.mainnet)),
                        rpcURL: nil,
                        creationFlag: "--create-ethereum-mainnet-accounts"
                    ),
                    TestAccountConfiguration(
                        blockchain: .solana(.mainnet),
                        rpcURL: nil,
                        creationFlag: "--create-solana-mainnet-accounts"
                    ),
                    TestAccountConfiguration(
                        blockchain: .solana(.devnet),
                        rpcURL: commandLineURL(after: "--solana-rpc-url"),
                        creationFlag: "--create-solana-accounts"
                    ),
                    TestAccountConfiguration(
                        blockchain: .sui(.testnet),
                        rpcURL: commandLineURL(after: "--sui-rpc-url"),
                        creationFlag: "--create-sui-accounts"
                    ),
                    TestAccountConfiguration(
                        blockchain: .ton(.testnet),
                        rpcURL: nil,
                        creationFlag: "--create-ton-accounts"
                    ),
                    TestAccountConfiguration(
                        blockchain: .tron(.testnet),
                        rpcURL: commandLineURL(after: "--tron-rpc-url"),
                        creationFlag: "--create-tron-accounts"
                    )
                ]

                for configuration in accountConfigurations {
                    guard commandLineFlag(configuration.creationFlag) else {
                        continue
                    }

                    for _ in 0 ..< 2 {
                        try await accountService.makeAccount(
                            configuration.blockchain,
                            keyStore: keyStore,
                            rpcURLOverride: configuration.rpcURL,
                            bitcoinScriptType: configuration.bitcoinScriptType,
                            bitcoinBackend: configuration.bitcoinBackend
                        )
                    }
                }

                Logger.app.info("Initialized local testnet accounts.")
            } catch {
                Logger.app.error("\(String(describing: error), privacy: .public)")
            }
        }
    }

    func processPreStartupOptions() {
        #if os(macOS)
        // Otherwise AppKit treats unpaired `--flags` as files to open, and SwiftUI skips the initial window.
        UserDefaults.standard.register(defaults: ["NSTreatUnknownArgumentsAsOpen": "NO"])
        #endif

        if let storePath = Self.commandLineValue(after: "--store-path") {
            Inject.storeURLOverride = URL(fileURLWithPath: storePath)
        }

        if Self.commandLineFlag("--test") || isRunningXCTest {
            Logger.app.debug("Using test service injection mode.")
            Inject.mode = .test
        }
    }

    /// Xcode sets this environment variable on any process it launches to host XCTest,
    /// including plain unit tests that don't receive the app's own launch arguments.
    /// Detecting it here keeps every test run off the real on-disk store automatically.
    var isRunningXCTest: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    static func commandLineFlag(_ parameter: String) -> Bool {
        CommandLine.arguments.contains(parameter)
    }

    static func commandLineURL(after argument: String) -> URL? {
        guard let value = commandLineValue(after: argument) else {
            return nil
        }

        return URL(string: value)
    }

    static func commandLineValue(after argument: String) -> String? {
        guard let index = CommandLine.arguments.firstIndex(of: argument),
              CommandLine.arguments.count > index + 1 else {
            return nil
        }

        return CommandLine.arguments[index + 1]
    }
}

/// One entry in the `--mnemonic` bootstrap table. Each blockchain only gets
/// its 2 test accounts created when its own `creationFlag` is passed, so a
/// UI test that only exercises one chain doesn't pay for (or risk failing on)
/// the other chains' account creation.
private struct TestAccountConfiguration {
    let blockchain: Blockchain
    let rpcURL: URL?
    var bitcoinBackend: BitcoinBackendKind?
    var bitcoinScriptType: BitcoinScriptType?
    let creationFlag: String
}

#endif
