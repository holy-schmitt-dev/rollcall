// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "NetworkMap",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "NetworkMapCore", targets: ["NetworkMapCore"]),
        .executable(name: "NetworkMap", targets: ["NetworkMapApp"]),
    ],
    targets: [
        .target(name: "NetworkMapCore", resources: [.process("Resources")]),
        .executableTarget(name: "NetworkMapApp", dependencies: ["NetworkMapCore"]),
        // A development tool for tuning how devices are put into words; it is not copied into the app.
        .executableTarget(name: "words-probe", dependencies: ["NetworkMapCore"], path: "Sources/WordsProbe"),
        .testTarget(name: "NetworkMapCoreTests", dependencies: ["NetworkMapCore"]),
    ]
)
