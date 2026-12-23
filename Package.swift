// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Installia",
    defaultLocalization: "it",
    platforms: [.macOS(.v13)],
    targets: [
        // GitHub, costruzione e installazione delle app, senza interfaccia: è la parte coperta dai test.
        .target(name: "InstalliaCore"),
        .executableTarget(name: "Installia", dependencies: ["InstalliaCore"]),
        .testTarget(name: "InstalliaCoreTests", dependencies: ["InstalliaCore"]),
        .testTarget(name: "InstalliaTests", dependencies: ["Installia", "InstalliaCore"]),
    ],
    swiftLanguageModes: [.v5]
)
