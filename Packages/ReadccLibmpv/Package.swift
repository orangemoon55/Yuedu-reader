// swift-tools-version: 5.9
import PackageDescription
// MPVKit 1.0.0@288527dffbc6d3e63cce147fc7b520c64a791603, 28 verified inputs.
// Real private two-level dylib must be produced by build_mpv_capsule.py.
// Absence is a hard resolution gate, never a fake framework or disabled original player.
let package = Package(name: "ReadccLibmpv", platforms: [.iOS(.v17)],
 products: [.library(name: "Libmpv", targets: ["Libmpv"])],
 targets: [.binaryTarget(name: "Libmpv", path: "Libmpv.xcframework")])
