// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "FootballCore",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [.library(name: "FootballCore", targets: ["FootballCore"])],
    targets: [
        .target(name: "FootballCore"),
        .testTarget(name: "FootballCoreTests", dependencies: ["FootballCore"], resources: [.copy("Fixtures")])
    ]
)
