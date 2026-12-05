// swift-tools-version: 6.0
//
// Test-only package for the protocol layer. The Xcode app compiles the same
// files (SoundBar/Protocol) directly; this package exists so the protocol can be
// unit-tested from the command line:
//
//     swift test
//
import PackageDescription

let package = Package(
    name: "SoundcoreProtocol",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "SoundcoreProtocol", path: "SoundBar/Protocol"),
        .testTarget(
            name: "SoundcoreProtocolTests",
            dependencies: ["SoundcoreProtocol"],
            path: "Tests/SoundcoreProtocolTests"
        ),
    ]
)
