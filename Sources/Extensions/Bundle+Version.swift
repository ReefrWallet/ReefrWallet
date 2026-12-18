//
//  Bundle+Version.swift
//  Reefr Wallet
//
//  Created by Andrey Yurkevich on 09.12.26.
//  Copyright © 2026 Reefr Wallet. All rights reserved.
//

import Foundation

extension Bundle {
    /// `1.2.0 (345)`: marketing version and build number.
    var versionDescription: String {
        let version = object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(version) (\(build))"
    }
}
