// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Ping",
    platforms: [.macOS(.v13)],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0")
    ],
    targets: [
        .executableTarget(
            name: "Ping",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/Ping",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Network"),
                .linkedFramework("ServiceManagement"),
                // Where the app bundle keeps Sparkle.framework.
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
            ]
        )
    ]
)
