// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ReadccMediaChrome",
    platforms: [.iOS(.v17)],
    products: [.library(name: "ReadccMediaChrome", targets: ["ReadccMediaChrome"])],
    targets: [
        .target(name: "ReadccMediaChrome"),
        .testTarget(name: "ReadccMediaChromeTests", dependencies: ["ReadccMediaChrome"])
    ],
    swiftLanguageVersions: [.v5]
)
