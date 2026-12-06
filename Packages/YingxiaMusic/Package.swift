// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "YingxiaMusic",
    platforms: [.iOS(.v16), .macOS(.v13), .tvOS(.v16)],
    products: [.library(name: "YingxiaMusic", targets: ["YingxiaMusic"])],
    targets: [
        .target(name: "YingxiaMusic", linkerSettings: [
            .linkedFramework("AVFoundation"), .linkedFramework("AudioToolbox")
        ]),
        .testTarget(name: "YingxiaMusicTests", dependencies: ["YingxiaMusic"])
    ],
    swiftLanguageVersions: [.v5]
)
