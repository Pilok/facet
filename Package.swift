// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Facet",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Facet", targets: ["Facet"]),
        .executable(name: "facet-cli", targets: ["facet-cli"]),
    ],
    targets: [
        .target(name: "FacetCore"),
        .target(name: "FacetHardware", dependencies: ["FacetCore"]),
        .executableTarget(name: "facet-cli", dependencies: ["FacetCore", "FacetHardware"]),
        .executableTarget(name: "Facet", dependencies: ["FacetCore", "FacetHardware"]),
        .testTarget(name: "FacetCoreTests", dependencies: ["FacetCore"]),
    ]
)
