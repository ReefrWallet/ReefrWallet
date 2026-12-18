#!/usr/bin/env swift
// Archives the Mac app, exports it with Developer ID, notarizes and staples the app and a DMG,
// and writes the zip, DMG and SHA256SUMS to dist/. Run `make workspace` first.
// Usage: Scripts/release_macos.swift
// Environment: APPSTORE_API_KEY_ID, APPSTORE_ISSUER_ID, APPSTORE_API_PRIVATE_KEY_PATH (.p8);
// optional NOTARY_TIMEOUT (e.g. 60m), else notarization waits until Apple finishes.

import Foundation

struct Submission: Decodable {
    let id: String?
    let message: String?
    let status: String?
}

let buildDir = "build/macos"
let distDir = "dist"
let archivePath = "\(buildDir)/ReefrWallet.xcarchive"
let exportPath = "\(buildDir)/export"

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

/// Submits `path` for notarization, waits for the verdict and prints Apple's log unless accepted.
func notarize(_ path: String) {
    log("==> Notarizing \(path)")
    let credentials = [
        "--key",
        environment("APPSTORE_API_PRIVATE_KEY_PATH"),
        "--key-id",
        environment("APPSTORE_API_KEY_ID"),
        "--issuer",
        environment("APPSTORE_ISSUER_ID")
    ]
    let timeout = ProcessInfo.processInfo.environment["NOTARY_TIMEOUT"].map { ["--timeout", $0] } ?? []
    let output = run(
        "xcrun",
        "notarytool",
        "submit",
        path,
        "--wait",
        "--output-format",
        "json",
        arguments: credentials + timeout,
        capture: true,
        check: false
    )

    log(output)

    guard let submission = try? JSONDecoder().decode(Submission.self, from: Data(output.utf8)) else {
        fail("can't read notarytool's result")
    }

    guard submission.status != "Accepted" else {
        return
    }

    if let id = submission.id {
        run("xcrun", "notarytool", "log", id, arguments: credentials, check: false)
    }

    fail("notarization of \(path) ended with \(submission.status ?? submission.message ?? "no status")")
}

/// Runs `tool` with `leading` and `arguments`, returning stdout when `capture` is set.
@discardableResult
func run(
    _ tool: String,
    _ leading: String...,
    arguments: [String] = [],
    capture: Bool = false,
    check: Bool = true,
    in directory: String? = nil
) -> String {
    let process = Process()
    let output = Pipe()

    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = [tool] + leading + arguments

    if capture {
        process.standardOutput = output
    }

    if let directory {
        process.currentDirectoryURL = URL(fileURLWithPath: directory)
    }

    do {
        try process.run()
    } catch {
        fail("can't run \(tool): \(error)")
    }

    let data = capture ? output.fileHandleForReading.readDataToEndOfFile() : Data()
    process.waitUntilExit()

    if check, process.terminationStatus != 0 {
        fail("\(tool) \(leading.first ?? "") exited with \(process.terminationStatus)")
    }

    return (String(bytes: data, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
}

/// The full name of the identity that signed `app`, so the DMG is signed by the same one.
func signingIdentity(of app: String) -> String {
    let process = Process()
    let output = Pipe()

    process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
    process.arguments = ["--display", "--verbose=2", app]
    process.standardError = output

    do {
        try process.run()
    } catch {
        fail("can't run codesign: \(error)")
    }

    let text = String(bytes: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    process.waitUntilExit()

    guard let line = text.split(separator: "\n").first(where: { $0.hasPrefix("Authority=") }) else {
        fail("\(app) isn't signed")
    }

    return String(line.dropFirst("Authority=".count))
}

let fileManager = FileManager.default

// Fails now rather than after a 20-minute archive.
for name in ["APPSTORE_API_KEY_ID", "APPSTORE_API_PRIVATE_KEY_PATH", "APPSTORE_ISSUER_ID"] {
    _ = environment(name)
}

for directory in [buildDir, distDir] {
    try? fileManager.removeItem(atPath: directory)
    try fileManager.createDirectory(atPath: directory, withIntermediateDirectories: true)
}

log("==> Archiving")
run(
    "xcodebuild",
    "archive",
    arguments: [
        "-workspace",
        "ReefrWallet.xcworkspace",
        "-scheme",
        "ReefrWallet",
        "-configuration",
        "Release",
        "-destination",
        "generic/platform=macOS",
        "-archivePath",
        archivePath,
        "-skipMacroValidation",
        "-skipPackagePluginValidation"
    ]
)

log("==> Exporting")
run(
    "xcodebuild",
    "-exportArchive",
    arguments: [
        "-archivePath",
        archivePath,
        "-exportOptionsPlist",
        "CI/ExportOptions-macOS.plist",
        "-exportPath",
        exportPath
    ]
)

let exported = try fileManager.contentsOfDirectory(atPath: exportPath)

guard let appName = exported.first(where: { $0.hasSuffix(".app") }) else {
    fail("no app in \(exportPath)")
}

let app = "\(exportPath)/\(appName)"

guard
    let info = NSDictionary(contentsOfFile: "\(app)/Contents/Info.plist"),
    let version = info["CFBundleShortVersionString"] as? String,
    let build = info["CFBundleVersion"] as? String
else {
    fail("can't read the version of \(app)")
}

let name = "ReefrWallet-\(version)-\(build)"
let identity = signingIdentity(of: app)

let appZip = "\(buildDir)/notarize.zip"

// The app first, so it carries its own stapled ticket inside the DMG.
run("ditto", "-c", "-k", "--keepParent", app, appZip)
notarize(appZip)
run("xcrun", "stapler", "staple", app)
run("ditto", "-c", "-k", "--keepParent", app, "\(distDir)/\(name).zip")

log("==> Packaging \(name).dmg")
let staging = "\(buildDir)/dmg"
let dmg = "\(distDir)/\(name).dmg"
try fileManager.createDirectory(atPath: staging, withIntermediateDirectories: true)
run("ditto", app, "\(staging)/\(appName)")
try fileManager.createSymbolicLink(atPath: "\(staging)/Applications", withDestinationPath: "/Applications")
run("hdiutil", "create", "-volname", "Reefr Wallet", "-srcfolder", staging, "-fs", "APFS", "-format", "UDZO", dmg)
run("codesign", "--sign", identity, "--timestamp", dmg)
notarize(dmg)
run("xcrun", "stapler", "staple", dmg)

run("spctl", "--assess", "--type", "execute", "--verbose", app)
let sums = run("shasum", "-a", "256", "\(name).dmg", "\(name).zip", capture: true, in: distDir)
try (sums + "\n").write(toFile: "\(distDir)/SHA256SUMS", atomically: true, encoding: .utf8)

log("==> \(name): \(distDir)/")
