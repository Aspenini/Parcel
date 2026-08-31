// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Parcel",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "parcel", targets: ["parcel"]),
        .library(name: "ParcelKit", targets: ["ParcelKit"]),
    ],
    targets: [
        .target(
            name: "ParcelKit",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "parcel",
            dependencies: ["ParcelKit"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "ParcelKitTests",
            dependencies: ["ParcelKit"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
