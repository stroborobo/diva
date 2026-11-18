// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "probe",
    platforms: [.macOS("26.0")],
    dependencies: [.package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.3")],
    targets: [.executableTarget(name: "probe", dependencies: [.product(name: "FluidAudio", package: "FluidAudio")])],
    swiftLanguageModes: [.v5]
)
