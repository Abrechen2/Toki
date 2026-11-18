// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TokiCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "TokiCore", targets: ["TokiCore"])
    ],
    dependencies: [
        .package(url: "https://github.com/weichsel/ZIPFoundation.git", .upToNextMinor(from: "0.9.19")),
    ],
    targets: [
        .target(name: "TokiCore", dependencies: ["ZIPFoundation"]),
        .testTarget(name: "TokiCoreTests", dependencies: ["TokiCore", "ZIPFoundation"], exclude: ["TemplateExport/Fixtures"])
    ]
)
