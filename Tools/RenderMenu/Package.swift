// swift-tools-version: 6.0
import PackageDescription

// Assembled in .build/render-menu by scripts/render-menu.sh. Not part of the app.
let package = Package(
    name: "RenderMenu",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "FacetCore"),
        .target(name: "FacetHardware", dependencies: ["FacetCore"]),
        .executableTarget(name: "Facet", dependencies: ["FacetCore", "FacetHardware"], exclude: ["Resources"]),
    ]
)
