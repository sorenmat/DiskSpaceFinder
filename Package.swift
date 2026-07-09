// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "DiskSpaceFinder",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "DiskSpaceFinder", targets: ["DiskSpaceFinder"])
    ],
    targets: [
        .executableTarget(
            name: "DiskSpaceFinder"
        ),
        .testTarget(
            name: "DiskSpaceFinderTests",
            dependencies: ["DiskSpaceFinder"]
        )
    ]
)
