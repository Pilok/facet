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
        // Localizations are copied into the app bundle by scripts/build-app.sh.
        .executableTarget(name: "Facet", dependencies: ["FacetCore", "FacetHardware"], exclude: ["Resources"]),
        .testTarget(name: "FacetCoreTests", dependencies: ["FacetCore"]),
        // `motion.csv` is read from the sources.
        .testTarget(name: "FacetTests", dependencies: ["Facet", "FacetCore", "FacetHardware"], exclude: ["motion.csv"]),
    ]
)
