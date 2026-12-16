// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ScrollSwitch",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ScrollSwitchCore", targets: ["ScrollSwitchCore"]),
        .executable(name: "ScrollSwitch", targets: ["ScrollSwitch"]),
    ],
    targets: [
        .target(
            name: "ScrollSwitchCore",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .executableTarget(
            name: "ScrollSwitch",
            dependencies: ["ScrollSwitchCore"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "ScrollSwitchCoreTests",
            dependencies: ["ScrollSwitchCore"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
    ]
)
