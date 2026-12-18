// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "OmniBar",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "OmniBarCore", targets: ["OmniBarCore"]),
        .executable(name: "OmniBar", targets: ["OmniBar"])
    ],
    targets: [
        .target(
            name: "OmniBarCore",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "OmniBar",
            dependencies: ["OmniBarCore"],
            linkerSettings: [
                .linkedFramework("Carbon"),
                .linkedFramework("AppKit"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("IOKit")
            ]
        ),
        .testTarget(
            name: "OmniBarCoreTests",
            dependencies: ["OmniBarCore"]
        )
    ],
    swiftLanguageModes: [.v5]
)
