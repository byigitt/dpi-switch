// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DPISwitch",
    platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "DPISwitch")]
)
