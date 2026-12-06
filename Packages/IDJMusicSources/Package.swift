// swift-tools-version: 5.9
// GPL-3.0 adoption of my-name-is-alan/iDuanJu @8c7bea88f4dc6c8352c81f448fd6e86efa079bd5.
import PackageDescription

let package = Package(
    name: "IDJMusicSources",
    platforms: [.iOS(.v16), .macOS(.v14)],
    products: [.library(name: "IDJMusicSources", targets: ["IDJMusicSources"])],
    dependencies: [.package(path: "../QuickJS")],
    targets: [
        .target(name: "IDJMusicSources", dependencies: [.product(name: "CQuickJS", package: "QuickJS")],
                resources: [.process("Resources")],
                linkerSettings: [.linkedLibrary("z"), .linkedFramework("Security")]),
        .testTarget(name: "IDJMusicSourcesTests", dependencies: ["IDJMusicSources"])
    ]
)
