import Foundation
import WalletKit
import XCTest

/// Verifies that adding a watch-only Tron Nile account backfills its
/// TRC-20 token balances and transaction history from live TronGrid data.
/// Uses account 0 of `REEFR_TESTNET_MNEMONIC`, which holds Nile TRX and USDT.
@MainActor
final class WatchOnlyTronAccountUITests: XCTestCase {
    private var address = ""
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        try requireASCIIKeyboardLayout()

        let mnemonic = ProcessInfo.processInfo.environment["REEFR_TESTNET_MNEMONIC"] ?? ""
        try XCTSkipIf(mnemonic.isEmpty, "Set REEFR_TESTNET_MNEMONIC to watch its Nile account.")
        let path = try DerivationPath(string: "m/44'/195'/0'/0/0")
        let key = try Mnemonic.fromPhrase(mnemonic).toSeed().masterKey(curve: .secp256k1).derive(path).privateKey()
        address = try TronPKeySigner(network: .testnet, privateKey: key, derivationPath: path).address().string

        app = XCUIApplication(bundleIdentifier: "xyz.reefr.wallet")
        app.launchArguments = ["--test"]

        if let apiKey = ProcessInfo.processInfo.environment["TRONGRID_API_KEY"], !apiKey.isEmpty {
            app.launchEnvironment["TRONGRID_API_KEY"] = apiKey
        }
    }

    override func tearDown() {
        app = nil
    }

    func testWatchOnlyNileAccountShowsTokenBalancesAndTransactions() {
        app.launch()
        app.activate()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))

        addWatchOnlyTronAccount()

        let account = app.firstDescendant(withIdentifier: "sidebar-account-label-Nile #1")
        XCTAssertTrue(account.waitForExistence(timeout: 20))
        account.click()

        // Allow the descending backfill to fetch history and discover TRC-20 balances.
        sleep(5)

        assertTokenBalances()
        assertTransactions()
    }
}

private extension WatchOnlyTronAccountUITests {
    func addWatchOnlyTronAccount() {
        let addMenu = app.firstDescendant(withIdentifier: "sidebar-add-menu")
        XCTAssertTrue(addMenu.waitForExistence(timeout: 10))
        addMenu.click()

        let watchOnlyItem = app.firstDescendant(withIdentifier: "sidebar-add-watch-only-account-item")
        XCTAssertTrue(watchOnlyItem.waitForExistence(timeout: 10))
        watchOnlyItem.click()

        let blockchainPicker = app.popUpButtons["add-account-blockchain-picker"]
        XCTAssertTrue(blockchainPicker.waitForExistence(timeout: 10))
        blockchainPicker.click()
        app.menuItems["Tron"].click()

        let networkPicker = app.popUpButtons["add-account-network-picker"]
        XCTAssertTrue(networkPicker.waitForExistence(timeout: 10))
        networkPicker.click()
        app.menuItems["Nile"].click()

        let addressField = app.firstDescendant(withIdentifier: "add-account-watch-address-field")
        XCTAssertTrue(addressField.waitForExistence(timeout: 10))
        addressField.click()
        addressField.typeText(address)

        let submitButton = app.firstDescendant(withIdentifier: "add-account-submit-button")
        XCTAssertTrue(submitButton.waitForExistence(timeout: 10))
        submitButton.click()
    }

    func assertTokenBalances() {
        let balancesTab = app
            .descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Token Balances"))
            .firstMatch
        XCTAssertTrue(balancesTab.waitForExistence(timeout: 10))
        balancesTab.click()

        let balancesContent = app.firstDescendant(withIdentifier: "account-balances-content")
        XCTAssertTrue(
            balancesContent.waitForExistence(timeout: 10),
            "Expected the Tron Nile watch-only account to display balances."
        )

        let visibleBalances = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "balance-row-visible-"))
        XCTAssertTrue(
            visibleBalances.allElementsBoundByIndex.contains { $0.text.contains("Tron") || $0.text.contains("TRX") },
            "Expected the native TRX balance to appear outside the hidden section."
        )

        app.expandHiddenBalances()

        let hiddenBalances = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "balance-row-hidden-"))
        XCTAssertTrue(
            hiddenBalances.count >= 2,
            "Expected a few hidden TRC-20 token balances, found \(hiddenBalances.count)."
        )
    }

    func assertTransactions() {
        let transactionsTab = app
            .descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Transactions"))
            .firstMatch
        XCTAssertTrue(transactionsTab.waitForExistence(timeout: 10))
        transactionsTab.click()

        let transactionCount = app.staticTexts["account-transactions-count"]
        XCTAssertTrue(transactionCount.waitForExistence(timeout: 10))

        let count = Int(transactionCount.text.split(separator: " ").first ?? "") ?? 0
        XCTAssertGreaterThanOrEqual(
            count,
            2,
            "Expected a few synced transactions, got: \(transactionCount.text)"
        )
    }
}

private extension XCUIApplication {
    func firstDescendant(withIdentifier identifier: String) -> XCUIElement {
        descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@", identifier))
            .firstMatch
    }
}
