// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "ClaudeTrafficLight",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "ClaudeTrafficLight",
            path: "ClaudeTrafficLight",
            exclude: ["Info.plist"]
        ),
        .testTarget(
            name: "ClaudeTrafficLightTests",
            dependencies: ["ClaudeTrafficLight"],
            path: "ClaudeTrafficLightTests"
        )
    ]
)
