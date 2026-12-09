// swift-tools-version: 5.9
// SPDX-License-Identifier: GPL-3.0-only
import PackageDescription

let package = Package(
    name: "IDJShortDrama",
    platforms: [.iOS(.v17)],
    products: [.library(name: "IDJShortDrama", targets: ["IDJShortDrama"])],
    dependencies: [.package(path: "../QuickJS")],
    targets: [
        .target(name: "IDJShortDrama", dependencies: [.product(name: "CQuickJS", package: "QuickJS")], resources: [.process("Resources")]),
        .testTarget(name: "IDJShortDramaTests", dependencies: ["IDJShortDrama"], resources: [.process("Fixtures")])
    ],
    swiftLanguageVersions: [.v5]
)
