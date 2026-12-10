// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "ReadccPythonHost", platforms: [.iOS(.v17)],
    products: [.library(name: "ReadccPythonHost", targets: ["ReadccPythonHost"])],
    targets: [.target(name: "ReadccPythonHost", path: "Sources/ReadccPythonHost",
        exclude: ["official-headers"], publicHeadersPath: "include",
        cSettings: [.headerSearchPath("official-headers"), .define("_GNU_SOURCE")],
        linkerSettings: [.linkedLibrary("dl", .when(platforms: [.linux]))])]
)
