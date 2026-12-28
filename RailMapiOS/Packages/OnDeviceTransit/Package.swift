// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "OnDeviceTransit",
    // macOS is only there to run the tests without a simulator.
    platforms: [.iOS(.v18), .macOS(.v14)],
    products: [
        .library(name: "OnDeviceTransit", targets: ["OnDeviceTransit"])
    ],
    dependencies: [
        .package(url: "https://github.com/RailMapiOS/LocomoSwift", from: "2.1.0")
    ],
    targets: [
        .target(
            name: "OnDeviceTransit",
            dependencies: [
                .product(name: "LocomoSwiftGTFS", package: "LocomoSwift"),
                .product(name: "LocomoSwiftRT", package: "LocomoSwift")
            ]
        ),
        .testTarget(name: "OnDeviceTransitTests", dependencies: ["OnDeviceTransit"])
    ]
)
