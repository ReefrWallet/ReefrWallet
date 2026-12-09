#!/usr/bin/env swift
// Generates Tuist/ProjectDescriptionHelpers/Project+Version.swift from git:
// build number is the commit count, version is RELEASE_TAG or else the last tag.
// Usage: [RELEASE_TAG=x.y.z] Scripts/make_versions.swift

import Foundation

let versionsPath = "Tuist/ProjectDescriptionHelpers/Project+Version.swift"

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("error: \(message)\n".utf8))
    exit(1)
}

/// Runs git with `arguments`, returning trimmed stdout, or nil if git fails.
func git(_ arguments: String...) -> String? {
    let process = Process()
    let output = Pipe()

    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = ["git"] + arguments
    process.standardError = FileHandle.nullDevice
    process.standardOutput = output

    do {
        try process.run()
    } catch {
        fail("can't run git: \(error)")
    }

    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()

    guard process.terminationStatus == 0 else {
        return nil
    }

    return String(decoding: data, as: UTF8.self)
        .trimmingCharacters(in: .whitespacesAndNewlines)
}

/// `MAJOR.MINOR.PATCH` of `tag`, e.g. `1.2` → `1.2.0`, `1.0.0-pre1` → `1.0.0`.
func marketingVersion(from tag: String) -> String {
    var parts = tag.split(separator: ".", omittingEmptySubsequences: false)
        .map { Int($0.prefix(while: \.isNumber)) ?? 0 }
    parts += Array(repeating: 0, count: max(0, 3 - parts.count))

    return "\(parts[0]).\(parts[1]).\(parts[2])"
}

guard let buildNumber = git("rev-list", "--count", "HEAD") else {
    fail("can't count git commits")
}

let releaseTag = ProcessInfo.processInfo.environment["RELEASE_TAG"].flatMap { $0.isEmpty ? nil : $0 }
let version = marketingVersion(from: releaseTag ?? git("describe", "--tags", "--abbrev=0") ?? "0.0.0")

let contents = """
// This file is auto-generated. Any changes will be lost.

import ProjectDescription

public extension Project {
    /// Current project build number based on git commits count.
    static let currentBuildNumber: String = "\(buildNumber)"

    /// Current project version based on the latest git tag.
    static let currentVersion: String = "\(version)"
}

"""

do {
    try contents.write(toFile: versionsPath, atomically: true, encoding: .utf8)
} catch {
    fail("can't write \(versionsPath): \(error)")
}
