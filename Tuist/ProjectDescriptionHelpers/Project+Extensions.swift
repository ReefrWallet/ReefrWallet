//
//  Project+Extensions.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 20.12.25.
//  Copyright © 2025 Reefr Wallet. All rights reserved.
//

import Foundation
import ProjectDescription

public extension Project {
    static let bundleIdPrefix = "xyz.reefr"
    static let appBundleId = bundleIdPrefix + ".wallet"
    static let appGroup = "group." + bundleIdPrefix

    static let iOSTargetVersion = "18.0"
    static let macOSTargetVersion = "15.0"

    static let iOSDeploymentTargets = DeploymentTargets.iOS(iOSTargetVersion)
    static let macOSDeploymentTargets = DeploymentTargets.macOS(macOSTargetVersion)
    static let deploymentTargets = DeploymentTargets.multiplatform(iOS: iOSTargetVersion, macOS: macOSTargetVersion)

    static let developmentTeam = "5K3Q883WHX"
    static let organizationName = "Reefr Wallet"

    static let commonInfoPlist: [String: Plist.Value] = [
        "CFBundleIdentifier": "$(PRODUCT_BUNDLE_IDENTIFIER)",
        "CFBundleShortVersionString": "$(MARKETING_VERSION)",
        "CFBundleVersion": "$(CURRENT_PROJECT_VERSION)",
        "NSHumanReadableCopyright": "Copyright © \(currentYear) \(organizationName)"
    ]

    /// Version and build number, shown in the target's General tab.
    static let versionSettings: SettingsDictionary = [
        "CURRENT_PROJECT_VERSION": .string(currentBuildNumber),
        "MARKETING_VERSION": .string(currentVersion)
    ]
}

private extension Project {
    static var currentYear: String {
        Date.now.formatted(.dateTime.year())
    }
}
