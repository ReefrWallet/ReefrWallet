import Foundation
import ProjectDescription
import ProjectDescriptionHelpers

/// Live-network credentials forwarded from the generating shell into the test
/// targets.
///
/// Tuist only passes `TUIST_`-prefixed variables through to a manifest, so the
/// generating shell must export each one as `TUIST_<NAME>` too. The values are
/// written in plain text into the generated (git-ignored) schemes.
private let testEnvironmentVariables: [String: EnvironmentVariable] = {
    let keys = [
        "APTOS_API_KEY",
        "BLOCKFROST_MAINNET_PROJECT_ID",
        "BLOCKFROST_PREPROD_PROJECT_ID",
        "COINGECKO_API_KEY",
        "ETHERSCAN_API_KEY",
        "REEFR_TESTNET_MNEMONIC",
        "TONCENTER_API_KEY",
        "TRONGRID_API_KEY"
    ]

    return keys.reduce(into: [:]) { variables, key in
        guard let value = ProcessInfo.processInfo.environment["TUIST_\(key)"], !value.isEmpty else {
            return
        }

        variables[key] = .environmentVariable(value: value, isEnabled: true)
    }
}()

// MARK: Targets

private let allOrientations: [Plist.Value] = [
    "UIInterfaceOrientationPortrait",
    "UIInterfaceOrientationPortraitUpsideDown",
    "UIInterfaceOrientationLandscapeLeft",
    "UIInterfaceOrientationLandscapeRight"
]

private let walletInfoPlist: [String: Plist.Value] = Project.commonInfoPlist.merging([
    "CFBundleDevelopmentRegion": "$(DEVELOPMENT_LANGUAGE)",
    "CFBundleDisplayName": "$(INFOPLIST_KEY_CFBundleDisplayName)",
    "CFBundleExecutable": "$(EXECUTABLE_NAME)",
    "CFBundleInfoDictionaryVersion": "6.0",
    "CFBundleName": "$(PRODUCT_NAME)",
    "CFBundlePackageType": "$(PRODUCT_BUNDLE_PACKAGE_TYPE)",
    "CFBundleURLTypes": .array([
        .dictionary([
            "CFBundleTypeRole": "Viewer",
            "CFBundleURLName": .string(Project.appBundleId + ".walletconnect"),
            "CFBundleURLSchemes": .array(["wc", "reefr"])
        ])
    ]),
    "LSApplicationCategoryType": "$(INFOPLIST_KEY_LSApplicationCategoryType)",
    "NSCameraUsageDescription": "Reefr Wallet uses the camera to scan WalletConnect QR codes.",
    "NSFaceIDUsageDescription": "Reefr Wallet uses Face ID to unlock your local keys.",
    "SUEnableAutomaticChecks": true,
    "SUFeedURL": .string(Project.sparkleFeedURL),
    "SUPublicEDKey": .string(Project.sparklePublicEDKey),
    "UIApplicationSceneManifest": .dictionary(["UIApplicationSupportsMultipleScenes": true]),
    "UILaunchStoryboardName": "LaunchScreen",
    "UISupportedInterfaceOrientations~ipad": .array(allOrientations),
    "UISupportedInterfaceOrientations~iphone": .array(allOrientations)
]) { $1 }

private let wallet: Target = .target(
    name: "ReefrWallet",
    destinations: [.mac, .iPhone, .iPad],
    product: .app,
    bundleId: Project.appBundleId,
    deploymentTargets: Project.deploymentTargets,
    infoPlist: .dictionary(walletInfoPlist),
    resources: [
        .glob(pattern: "Resources/**/*", excluding: ["Resources/LaunchScreen.storyboard"]),
        .glob(pattern: "Resources/LaunchScreen.storyboard", inclusionCondition: .when([.ios]))
    ],
    buildableFolders: ["Sources"],
    entitlements: .dictionary([
        "com.apple.security.application-groups": .array([.string(Project.appGroup)])
    ]),
    scripts: [
        .trustMise,
        .swiftLint("Sources")
    ],
    dependencies: [
        .external(name: "RequestPool"),
        .external(name: "WalletConnect"),
        .external(name: "Sparkle", condition: .when([.macos])),
        .external(name: "SwiftyBeaver"),
        .external(name: "WalletKit")
    ],
    settings: .settings(
        base: [
            "CODE_SIGN_STYLE": "Manual",
            "ENABLE_HARDENED_RUNTIME": true,
            "INFOPLIST_KEY_CFBundleDisplayName": "Reefr Wallet",
            "INFOPLIST_KEY_LSApplicationCategoryType": "public.app-category.finance"
        ],
        debug: [
            "CODE_SIGN_IDENTITY": "Apple Development",
            "CODE_SIGN_IDENTITY[sdk=iphoneos*]": "iPhone Developer",
            "CODE_SIGN_IDENTITY[sdk=macosx*]": "Mac Developer",
            "PROVISIONING_PROFILE_SPECIFIER[sdk=iphoneos*]": "Reefr iOS Apple Development",
            "PROVISIONING_PROFILE_SPECIFIER[sdk=macosx*]": "Reefr macOS App Development"
        ],
        release: [
            "CODE_SIGN_IDENTITY[sdk=iphoneos*]": "iPhone Distribution",
            "CODE_SIGN_IDENTITY[sdk=macosx*]": "Developer ID Application",
            "PROVISIONING_PROFILE_SPECIFIER[sdk=iphoneos*]": "Reefr iOS AppStore Distribution",
            "PROVISIONING_PROFILE_SPECIFIER[sdk=macosx*]": "Reefr macOS Developer ID Application"
        ]
    )
)

/// Tests that need WalletKitTesting, which is macOS-only for now.
private let iosTestExclusions: [String] = [
    "AnvilTestSupport.swift",
    "AptosTransactionServiceTests.swift",
    "BalancesServiceTests.swift",
    "DatabaseServiceDeleteAllTests.swift",
    "EthereumDappProviderTests.swift",
    "RelaunchBalanceSyncTests.swift",
    "SolanaDappProviderFixture.swift",
    "SolanaDappProviderTests.swift",
    "TransactionServiceTests.swift",
    "TransactionSyncServiceTests.swift"
]

private let iosTests: Target = .target(
    name: "ReefrWalletTests-iOS",
    destinations: [.iPhone, .iPad],
    product: .unitTests,
    bundleId: Project.appBundleId + ".tests",
    deploymentTargets: Project.iOSDeploymentTargets,
    infoPlist: .default,
    resources: ["TestVectors/**/*"],
    buildableFolders: [
        .folder("Tests", exceptions: .exceptions([.exception(excluded: iosTestExclusions)]))
    ],
    scripts: [
        .trustMise,
        .swiftLint("Tests")
    ],
    dependencies: [
        .target(name: "ReefrWallet"),
        .external(name: "RequestPoolTestServer")
    ],
    environmentVariables: testEnvironmentVariables
)

/// UI tests that need WalletKitTesting or subprocesses, which are macOS-only for now.
private let iosUITestExclusions: [String] = [
    "AnvilTransactionHistoryUITests.swift",
    "BitcoinForwardSyncUITests.swift",
    "BrowserAccountSelectorUITests.swift",
    "DappBrowserUITests.swift",
    "DappConnectionUITests.swift",
    "EthereumForwardSyncUITests.swift",
    "LocalDappServer.swift",
    "NFTSendUITests.swift",
    "RelaunchBalanceSyncUITests.swift",
    "SeedPhraseFieldMacUITests.swift",
    "SolanaForwardSyncUITests.swift",
    "SolanaStakingUITests.swift",
    "SuiForwardSyncUITests.swift",
    "SuiTransactionHistoryUITests.swift",
    "TonTestnetJettonUITests.swift",
    "TonTestnetTransferUITests.swift",
    "TronTRXTransferUITests.swift",
    "TronUSDTTransferUITests.swift",
    "UniswapConnectionUITests.swift",
    "WatchOnlySuiAccountUITests.swift",
    "WatchOnlyTronAccountUITests.swift"
]

private let iosUITests: Target = .target(
    name: "ReefrWalletUITests-iOS",
    destinations: [.iPhone, .iPad],
    product: .uiTests,
    bundleId: Project.appBundleId + ".uitests",
    deploymentTargets: Project.iOSDeploymentTargets,
    infoPlist: .default,
    resources: ["TestVectors/**/*"],
    buildableFolders: [
        .folder("UITests", exceptions: .exceptions([.exception(excluded: iosUITestExclusions)]))
    ],
    scripts: [
        .trustMise,
        .swiftLint("UITests")
    ],
    dependencies: [
        .target(name: "ReefrWallet"),
        .external(name: "BigInt"),
        .external(name: "GRPCCore"),
        .external(name: "GRPCNIOTransportHTTP2Posix"),
        .external(name: "SwiftProtobuf"),
        .external(name: "GRPCProtobuf")
    ],
    settings: .settings(base: [
        "TEST_TARGET_NAME": "ReefrWallet"
    ]),
    environmentVariables: testEnvironmentVariables
)

private let macOSTests: Target = .target(
    name: "ReefrWalletTests-macOS",
    destinations: [.mac],
    product: .unitTests,
    bundleId: Project.appBundleId + ".tests",
    deploymentTargets: Project.macOSDeploymentTargets,
    infoPlist: .default,
    resources: ["TestVectors/**/*"],
    buildableFolders: ["Tests"],
    scripts: [
        .trustMise,
        .swiftLint("Tests")
    ],
    dependencies: [
        .target(name: "ReefrWallet"),
        .external(name: "RequestPoolTestServer"),
        .external(name: "WalletKitTesting")
    ],
    environmentVariables: testEnvironmentVariables
)

private let macOSUITests: Target = .target(
    name: "ReefrWalletUITests-macOS",
    destinations: [.mac],
    product: .uiTests,
    bundleId: Project.appBundleId + ".uitests",
    deploymentTargets: Project.macOSDeploymentTargets,
    infoPlist: .default,
    resources: ["TestVectors/**/*"],
    buildableFolders: ["UITests"],
    entitlements: .dictionary([
        "com.apple.security.network.server": .boolean(true)
    ]),
    scripts: [
        .trustMise,
        .swiftLint("UITests")
    ],
    dependencies: [
        .target(name: "ReefrWallet"),
        .external(name: "WalletKitTesting"),
        .external(name: "BigInt"),
        .external(name: "GRPCCore"),
        .external(name: "GRPCNIOTransportHTTP2Posix"),
        .external(name: "SwiftProtobuf"),
        .external(name: "GRPCProtobuf")
    ],
    settings: .settings(base: [
        "TEST_TARGET_NAME": "ReefrWallet"
    ]),
    environmentVariables: testEnvironmentVariables
)

// MARK: Schemes

private let walletScheme: Scheme = .scheme(
    name: wallet.name,
    shared: true,
    buildAction: .buildAction(targets: [.target(wallet.name)]),
    testAction: .targets(
        ["\(iosTests.name)", "\(macOSTests.name)", "\(macOSUITests.name)"],
        arguments: .arguments(environmentVariables: testEnvironmentVariables),
        options: .options(coverage: true, codeCoverageTargets: ["\(wallet.name)"])
    ),
    runAction: .runAction(
        executable: .executable(.target(wallet.name)),
        arguments: .arguments(launchArguments: [
            .launchArgument(name: "--drop-accounts", isEnabled: false),
            .launchArgument(name: "--drop-balances", isEnabled: false),
            .launchArgument(name: "--drop-tokens", isEnabled: false),
            .launchArgument(name: "--drop-transactions", isEnabled: false),
            .launchArgument(name: "--verbose", isEnabled: true)
        ])
    )
)

// MARK: - Project

let project = Project(
    name: "ReefrWallet",
    organizationName: Project.organizationName,
    settings: .settings(base: Project.versionSettings.merging([
        "CODE_SIGN_STYLE": "Automatic",
        "DEVELOPMENT_TEAM": .string(Project.developmentTeam),
        "ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS": true,
        "ENABLE_MODULE_VERIFIER": true,
        "ENABLE_USER_SCRIPT_SANDBOXING": true,
        "REGISTER_APP_GROUPS": true,
        "STRING_CATALOG_GENERATE_SYMBOLS": true
    ]) { $1 }),
    targets: [wallet, macOSTests, iosTests, iosUITests, macOSUITests],
    schemes: [walletScheme],
    additionalFiles: [
        ".github/**/*",
        "Docs/**/*",
        "Scripts/**/*.swift",
        "Tuist/**/*.swift",
        "Makefile",
        "Project.swift",
        "*.md"
    ]
)
