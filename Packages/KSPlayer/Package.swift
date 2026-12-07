// swift-tools-version:5.9
import PackageDescription
let package = Package(name: "KSPlayer", defaultLocalization: "en",
    platforms: [.iOS(.v15)],
    products: [.library(name: "KSPlayer", targets: ["KSPlayer"])],
    dependencies: [.package(url: "https://github.com/kingslay/FFmpegKit.git", revision: "85b77c589de0360c111de16752db86b60496d70b")],
    targets: [.target(name: "KSPlayer", dependencies: [.product(name: "FFmpegKit", package: "FFmpegKit"), "DisplayCriteria"], resources: [.process("Metal/Shaders.metal")]), .target(name: "DisplayCriteria")])
