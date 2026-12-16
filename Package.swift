// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DoomIOSInstaller",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "DoomIOSInstaller", targets: ["DoomIOSInstaller"])
    ],
    targets: [
        .executableTarget(
            name: "DoomIOSInstaller",
            path: "Sources",
            resources: [.process("../Assets")]
        )
    ]
)
