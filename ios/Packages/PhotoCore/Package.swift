// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PhotoCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "PhotoDomain", targets: ["PhotoDomain"]),
        .library(name: "ImageCore", targets: ["ImageCore"])
    ],
    targets: [
        .target(name: "PhotoDomain"),
        .target(name: "ImageCore", dependencies: ["PhotoDomain"]),
        .testTarget(name: "PhotoDomainTests", dependencies: ["PhotoDomain"]),
        .testTarget(
            name: "ImageCoreTests",
            dependencies: ["ImageCore", "PhotoDomain"],
            resources: [.copy("Fixtures/manifest.json")]
        )
    ],
    swiftLanguageModes: [.v6]
)
