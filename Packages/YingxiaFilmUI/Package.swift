// swift-tools-version: 6.0
import PackageDescription

// Source-derived Yingxia a30d60100d11b64599e9086f888f051239ae3593.
// Deliberately fails resolution when the THREE missing upstream XCFrameworks
// have not been legally prepared. No AVPlayer/empty fake replacement is supplied.
// Host must remove its old KSPlayer / FFmpeg6 package reference, and use this
// package's KSPlayer product: only ONE FFmpeg ABI may be linked in the process.
let package = Package(
    name: "YingxiaFilmUI",
    defaultLocalization: "zh-Hans",
    platforms: [.iOS("17.0")],
    products: [
        .library(name: "YingxiaFilmUI", targets: ["YingxiaFilmUI"]),
        .library(name: "KSPlayer", targets: ["KSPlayer"])
    ],
    dependencies: [
        .package(path: "../ReadccPythonHost"),
        .package(path: "../ReadccMediaChrome"),
        .package(url: "https://github.com/pointfreeco/swift-perception", exact: "2.0.10"),
        .package(url: "https://github.com/swiftlang/swift-syntax", exact: "600.0.1"),
        .package(url: "https://github.com/pointfreeco/xctest-dynamic-overlay", exact: "1.6.0")
    ],
    targets: [
        .target(name: "YingxiaFilmUI", dependencies: ["YingxiaFilmCore", "KSPlayer", "TVASR", .product(name: "ReadccMediaChrome", package: "ReadccMediaChrome"), .product(name: "Perception", package: "swift-perception")], path: "Sources/YingxiaFilmUI", exclude: ["Upstream/LocalHTMLHomeView.swift", "Upstream/LocalHTMLHomeBridge.swift", "Upstream/LocalHTMLHomeActions.swift", "Upstream/LocalHTMLHomeBrowser.swift", "Upstream/LocalHTMLHomeMedia.swift", "Upstream/LocalHTMLHomeNetwork.swift", "Upstream/Resources/local-html-home-sdk.js"], resources: [.process("Upstream/Resources"), .process("Upstream/Assets.xcassets"), .copy("PrivacyInfo.xcprivacy")], swiftSettings: [.swiftLanguageMode(.v5), .enableUpcomingFeature("BareSlashRegexLiterals")]),
        .target(name: "YingxiaFilmCore", dependencies: ["YingxiaQuickJS", "YingxiaTVMedia", "YingxiaTVDisc", "YingxiaApplePython", .product(name: "Perception", package: "swift-perception")], resources: [.process("Resources"), .copy("ScriptAssets"), .copy("RuntimeResources/NodeHost"), .copy("RuntimeResources/PythonHost"), .copy("RuntimeResources/ScriptHost"), .copy("RuntimeResources/sandbox")], swiftSettings: [.swiftLanguageMode(.v5), .enableUpcomingFeature("BareSlashRegexLiterals")]),
        .target(name: "YingxiaQuickJS", path: "Vendor/QuickJS", exclude: ["LICENSE", "UPSTREAM.md"], sources: ["quickjs.c", "libregexp.c", "libunicode.c", "dtoa.c", "TVScript.c"], publicHeadersPath: "include", cSettings: [.define("_GNU_SOURCE"), .define("QUICKJS_NG_BUILD"), .define("NDEBUG")]),
        .target(name: "YingxiaApplePython", dependencies: [.product(name: "ReadccPythonHost", package: "ReadccPythonHost")], path: "Sources/YingxiaApplePython", publicHeadersPath: "include"),
        .binaryTarget(name: "FFmpeg", path: "Vendor/FFmpeg/FFmpeg.xcframework"),
        .binaryTarget(name: "DiscNative", path: "Vendor/DiscNative/DiscNative.xcframework"),
        .binaryTarget(name: "TVASR", path: "Vendor/NativeASR/TVASR.xcframework"),
        .target(name: "YingxiaTVMedia", dependencies: ["FFmpeg"], publicHeadersPath: "include", cSettings: [.define("NDEBUG")], linkerSettings: [.linkedLibrary("z"), .linkedFramework("AudioToolbox"), .linkedFramework("VideoToolbox"), .linkedFramework("CoreMedia"), .linkedFramework("CoreVideo")]),
        .target(name: "YingxiaTVDisc", dependencies: ["DiscNative"], publicHeadersPath: "include", linkerSettings: [.linkedLibrary("iconv"), .linkedFramework("CoreFoundation")]),
        .target(name: "YingxiaFFmpegKit", dependencies: ["FFmpeg"], path: "Vendor/FFmpegKit", exclude: ["UPSTREAM.md", "LICENSE"], publicHeadersPath: "include", linkerSettings: [.linkedLibrary("z"), .linkedLibrary("bz2"), .linkedLibrary("xml2"), .linkedLibrary("iconv"), .linkedFramework("Security"), .linkedFramework("AudioToolbox"), .linkedFramework("VideoToolbox"), .linkedFramework("CoreMedia"), .linkedFramework("CoreVideo"), .linkedFramework("CoreFoundation")]),
        .target(name: "YingxiaDisplayCriteria", path: "Vendor/KSPlayer/Sources/DisplayCriteria"),
        .target(name: "KSPlayer", dependencies: ["YingxiaFFmpegKit", "YingxiaDisplayCriteria"], path: "Vendor/KSPlayer/Sources/KSPlayer", resources: [.process("Metal/Shaders.metal")], swiftSettings: [.swiftLanguageMode(.v5)])
    ]
)
