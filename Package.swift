// swift-tools-version: 6.2
import PackageDescription
let package = Package(
    name: "NativeColumns", platforms: [.macOS(.v14)],
    products: [.executable(name: "native-columns", targets: ["Preview"])],
    targets: [
        .target(name: "Columns"),
        .target(name: "SpaceBridge"),
        .executableTarget(name: "Preview", dependencies: ["Columns", "SpaceBridge"]),
        .testTarget(name: "ColumnsTests", dependencies: ["Columns", "Preview"])
    ])
