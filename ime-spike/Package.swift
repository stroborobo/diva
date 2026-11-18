// swift-tools-version: 6.0
// Spike: Diva as an input method. Parakeet's live text goes into the focused
// field as marked text. The Makefile wraps the binary into an input method
// bundle; see README.md in the repo root.
import PackageDescription

let package = Package(
    name: "DivaSpike",
    platforms: [.macOS("26.0")],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.3"),
    ],
    targets: [
        .executableTarget(
            name: "DivaSpike",
            dependencies: [.product(name: "FluidAudio", package: "FluidAudio")]
        ),
    ],
    swiftLanguageModes: [.v5]
)
