#!/usr/bin/env swift
// Installs active provisioning profiles by name from App Store Connect.
// Usage: Scripts/download_profiles.swift <profile name>...
// Environment: APPSTORE_API_KEY_ID, APPSTORE_ISSUER_ID, APPSTORE_API_PRIVATE_KEY_PATH (.p8).

import CryptoKit
import Foundation

struct ProfilesResponse: Decodable {
    struct Profile: Decodable {
        struct Attributes: Decodable {
            let name: String
            let profileContent: String
            let profileType: String
            let uuid: String
        }

        let attributes: Attributes
    }

    let data: [Profile]
}

func base64URL(_ data: Data) -> String {
    data.base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

func environment(_ name: String) -> String {
    guard let value = ProcessInfo.processInfo.environment[name], !value.isEmpty else {
        fail("\(name) is not set")
    }

    return value
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("error: \(message)\n".utf8))
    exit(1)
}

func log(_ message: String) {
    FileHandle.standardOutput.write(Data("\(message)\n".utf8))
}

func token() throws -> String {
    let pem = try String(contentsOfFile: environment("APPSTORE_API_PRIVATE_KEY_PATH"), encoding: .utf8)
    let key = try P256.Signing.PrivateKey(pemRepresentation: pem)
    let now = Int(Date.now.timeIntervalSince1970)
    let header = try JSONSerialization.data(withJSONObject: [
        "alg": "ES256",
        "kid": environment("APPSTORE_API_KEY_ID"),
        "typ": "JWT"
    ])
    let payload = try JSONSerialization.data(withJSONObject: [
        "aud": "appstoreconnect-v1",
        "exp": now + 600,
        "iat": now,
        "iss": environment("APPSTORE_ISSUER_ID")
    ] as [String: Any])
    let input = "\(base64URL(header)).\(base64URL(payload))"
    let signature = try key.signature(for: Data(input.utf8))

    return "\(input).\(base64URL(signature.rawRepresentation))"
}

let names = CommandLine.arguments.dropFirst()
guard !names.isEmpty else {
    fail("usage: download_profiles.swift <profile name>...")
}

let bearer = try token()
let home = FileManager.default.homeDirectoryForCurrentUser
let directories = [
    home.appending(path: "Library/Developer/Xcode/UserData/Provisioning Profiles"),
    home.appending(path: "Library/MobileDevice/Provisioning Profiles")
]

for name in names {
    var components = URLComponents(string: "https://api.appstoreconnect.apple.com/v1/profiles")!
    components.queryItems = [
        URLQueryItem(name: "fields[profiles]", value: "name,profileContent,profileType,uuid"),
        URLQueryItem(name: "filter[name]", value: name),
        URLQueryItem(name: "filter[profileState]", value: "ACTIVE")
    ]
    var request = URLRequest(url: components.url!)
    request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")

    let (data, response) = try await URLSession.shared.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
        fail("\(name): \(String(bytes: data, encoding: .utf8) ?? "unreadable response")")
    }

    let profiles = try JSONDecoder().decode(ProfilesResponse.self, from: data).data
        .filter { $0.attributes.name == name }

    guard !profiles.isEmpty else {
        fail("no active profile named \"\(name)\"")
    }

    for profile in profiles {
        guard let content = Data(base64Encoded: profile.attributes.profileContent) else {
            fail("\(name): invalid profile content")
        }

        // Xcode keeps macOS profiles as .provisionprofile.
        let fileExtension = profile.attributes.profileType.hasPrefix("MAC_") ? "provisionprofile" : "mobileprovision"
        for directory in directories {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try content.write(to: directory.appending(path: "\(profile.attributes.uuid).\(fileExtension)"))
        }

        log("Installed \"\(name)\" (\(profile.attributes.uuid))")
    }
}
