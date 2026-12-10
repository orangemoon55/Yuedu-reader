// swift-tools-version: 5.9
// GPL-3.0-only; iDuanJu 8c7bea88f4dc6c8352c81f448fd6e86efa079bd5.
// Candidate manifest. Dependency resolution/Apple compilation NOT run.
// MPVKit matches upstream project.yml's UNLOCKED requirement; release gate requires exact revision + artifacts.
import PackageDescription

let package = Package(
    name: "IDJNativeUI",
    platforms: [.iOS(.v17)],
    products: [.library(name: "IDJNativeUI", targets: ["IDJNativeUI"])],
    dependencies: [
        .package(path: "../ReadccPythonHost"),
        .package(path: "../QuickJS"),
        .package(path: "../ReadccMediaChrome"),
        .package(path: "../ReadccLibmpv")
    ],
    targets: [
        .target(name: "CPythonHost", dependencies: [.product(name: "ReadccPythonHost", package: "ReadccPythonHost")], path: "Sources/CPythonHost", publicHeadersPath: "include"),
        .target(
            name: "IDJNativeUI",
            dependencies: [
                "CPythonHost",
                .product(name: "CQuickJS", package: "QuickJS"),
                .product(name: "ReadccMediaChrome", package: "ReadccMediaChrome"),
                .product(name: "Libmpv", package: "ReadccLibmpv")
            ],
            path: "Sources/IDJNativeUI",
            resources: [.copy("Resources/Licenses"), .copy("Resources/tvbox"), .process("Resources/medusa_tables.bin")],
            linkerSettings: [.linkedLibrary("z"), .linkedFramework("AVFoundation"),
                             .linkedFramework("AVKit"), .linkedFramework("Security")]
        )
    ],
    swiftLanguageVersions: [.v5]
)
