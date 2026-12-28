// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Asmodeus",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "SharedModels", targets: ["SharedModels"]),
        .library(name: "FirewallAgentCore", targets: ["FirewallAgentCore"]),
        .executable(name: "firewall-agent", targets: ["firewall-agent"])
    ],
    dependencies: [
        .package(url: "https://github.com/hummingbird-project/hummingbird.git", from: "2.30.0"),
        .package(url: "https://github.com/hummingbird-project/hummingbird-websocket.git", from: "2.8.0"),
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.12.0")
    ],
    targets: [
        .target(
            name: "SharedModels",
            path: "SharedModels/Sources/SharedModels"
        ),
        .target(
            name: "FirewallAgentCore",
            dependencies: [
                "SharedModels",
                .product(name: "Hummingbird", package: "hummingbird"),
                .product(name: "HummingbirdWebSocket", package: "hummingbird-websocket"),
                .product(name: "GRDB", package: "GRDB.swift")
            ],
            path: "FirewallAgent/Sources/FirewallAgentCore"
        ),
        .executableTarget(
            name: "firewall-agent",
            dependencies: ["FirewallAgentCore"],
            path: "FirewallAgent/Sources/firewall-agent"
        ),
        .testTarget(
            name: "SharedModelsTests",
            dependencies: ["SharedModels"],
            path: "SharedModels/Tests/SharedModelsTests"
        ),
        .testTarget(
            name: "FirewallAgentTests",
            dependencies: ["FirewallAgentCore", "SharedModels"],
            path: "FirewallAgent/Tests/FirewallAgentTests"
        )
    ]
)
