// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Bio",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "BioCore",
            targets: ["BioCore"]
        ),
        .executable(
            name: "Bio",
            targets: ["Bio"]
        )
    ],
    targets: [
        .target(
            name: "BioCore",
            dependencies: [],
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("DiskArbitration"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .executableTarget(
            name: "Bio",
            dependencies: ["BioCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("Metal")
            ]
        ),
        .testTarget(
            name: "BioCoreTests",
            dependencies: ["BioCore"]
        )
    ]
)
