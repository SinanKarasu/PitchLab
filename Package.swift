// swift-tools-version: 5.9
// Copyright (c) 2026 Sinan Karasu
// SPDX-License-Identifier: MIT
import PackageDescription

let package = Package(
    name: "PitchLab",
    platforms: [.macOS("15.0"), .iOS("18.0"), .visionOS("2.0")],
    products: [.library(name: "PitchLabCore", targets: ["PitchLabCore"])],
    targets: [
        .target(name: "BasicPitch", path: "Vendor/BasicPitch",
                exclude: ["LICENSE-MIT", "LICENSE-APACHE", "NOTICE-Spotify"],
                resources: [.copy("Resources")]),
        .target(name: "PitchLabCore", dependencies: ["BasicPitch"]),
        .testTarget(name: "PitchLabCoreTests", dependencies: ["PitchLabCore"])
    ]
)
