// swift-tools-version: 6.0
// Diva: menu bar app (Diva), its input method (DivaIME) and the pure rules
// both follow (DivaCore). The Makefile wraps the executables into bundles.
import PackageDescription

let package = Package(
    name: "Diva",
    platforms: [.macOS("26.0")],
    products: [.library(name: "DivaCore", targets: ["DivaCore"])],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.3"),
    ],
    targets: [
        .target(name: "DivaCore"),
        .executableTarget(
            name: "Diva",
            dependencies: ["DivaCore", .product(name: "FluidAudio", package: "FluidAudio")]
        ),
        .executableTarget(name: "DivaIME", dependencies: ["DivaCore"]),
        .testTarget(name: "DivaCoreTests", dependencies: ["DivaCore"]),
    ],
    swiftLanguageModes: [.v5]
)
