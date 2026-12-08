// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "InputSourceLock",
    platforms: [.macOS(.v11)],
    products: [.executable(name: "input-source-lock", targets: ["InputSourceLock"])],
    targets: [
        .executableTarget(name: "InputSourceLock"),
        .testTarget(name: "InputSourceLockTests", dependencies: ["InputSourceLock"]),
    ]
)
