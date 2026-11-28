// swift-tools-version: 6.0
// Live side-by-side comparison of speech recognizers for Diva: one microphone,
// five engines, every text version logged. See README.md next to this file.
import PackageDescription

let package = Package(
    name: "asr-bench",
    platforms: [.macOS("26.0")], // SpeechAnalyzer
    dependencies: [
        // Parakeet v3 and Nemotron 3.5 streaming as CoreML on the Neural Engine
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.3"),
        // Whisper large-v3-turbo as CoreML
        .package(url: "https://github.com/argmaxinc/WhisperKit.git", exact: "1.1.1"),
    ],
    targets: [
        .executableTarget(
            name: "asr-bench",
            dependencies: [
                .product(name: "FluidAudio", package: "FluidAudio"),
                .product(name: "WhisperKit", package: "WhisperKit"),
            ],
            exclude: ["Info.plist"],
            linkerSettings: [
                // A command line tool has no bundle; the embedded Info.plist
                // carries the usage texts macOS asks for microphone and speech.
                .unsafeFlags(["-Xlinker", "-sectcreate", "-Xlinker", "__TEXT", "-Xlinker", "__info_plist",
                              "-Xlinker", "Sources/asr-bench/Info.plist"]),
            ]
        ),
    ],
    swiftLanguageModes: [.v5]
)
