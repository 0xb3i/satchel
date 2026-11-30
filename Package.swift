// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Satchel",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "Satchel",
            path: "Sources/Satchel",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("IOKit"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .testTarget(
            name: "SatchelTests",
            dependencies: ["Satchel"],
            path: "Tests/SatchelTests"
        ),
    ]
)
