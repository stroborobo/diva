// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "windowed",
    platforms: [.macOS("26.0")],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.3"),
        .package(path: "../.."),
    ],
    targets: [.executableTarget(name: "windowed", dependencies: [
        .product(name: "FluidAudio", package: "FluidAudio"), .product(name: "DivaCore", package: "Diva")])],
    swiftLanguageModes: [.v5]
)
