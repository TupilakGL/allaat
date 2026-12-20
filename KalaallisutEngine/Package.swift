// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KalaallisutEngine",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "KalaallisutEngine", targets: ["KalaallisutEngine"]),
        .library(name: "KeyboardUI", targets: ["KeyboardUI"]),
        .library(name: "Entitlement", targets: ["Entitlement"]),
        .executable(name: "kalpredict", targets: ["kalpredict"]),
    ],
    targets: [
        .target(
            name: "KalaallisutEngine",
            swiftSettings: [.unsafeFlags(["-Ounchecked"], .when(configuration: .release))]
        ),
        .target(name: "KeyboardUI", dependencies: ["KalaallisutEngine"], resources: [.copy("Sounds")]),
        .target(name: "Entitlement"),
        .executableTarget(name: "kalpredict", dependencies: ["KalaallisutEngine"]),
        .executableTarget(name: "swipeeval", dependencies: ["KalaallisutEngine"]),
        .executableTarget(name: "slipeval", dependencies: ["KalaallisutEngine"]),
        .testTarget(name: "KalaallisutEngineTests", dependencies: ["KalaallisutEngine", "Entitlement"]),
    ]
)
