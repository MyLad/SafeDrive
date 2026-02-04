// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "SafeDrive",
    platforms: [
        .iOS(.v15)
    ],
    products: [
        .library(
            name: "SafeDrive",
            targets: ["SafeDrive"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/maplibre/maplibre-gl-native-distribution.git", from: "6.0.0"),
        .package(url: "https://github.com/maplibre/maplibre-navigation-ios.git", from: "4.1.0")
    ],
    targets: [
        .target(
            name: "SafeDrive",
            dependencies: [
                .product(name: "MapLibre", package: "maplibre-gl-native-distribution"),
                .product(name: "MapLibreNavigation", package: "maplibre-navigation-ios")
            ],
            path: "SafeDrive/Sources"
        )
    ]
)
