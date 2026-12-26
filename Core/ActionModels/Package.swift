// swift-tools-version: 6.0
// Modified for Dive from Stardive. See NOTICE.
import PackageDescription

let package = Package(
    name: "ActionModels",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "ActionModels", targets: ["ActionModels"])],
    dependencies: [.package(path: "../StardiveProtocol"), .package(path: "../RunnerClient")],
    targets: [
        .target(name: "ActionModels", dependencies: ["StardiveProtocol"]),
        .testTarget(
            name: "ActionModelsTests",
            dependencies: ["ActionModels", "StardiveProtocol", "RunnerClient"],
            exclude: ["Recordings"]
        ),
    ],
    swiftLanguageModes: [.v5]
)
