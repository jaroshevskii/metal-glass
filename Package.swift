// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "glass",
  platforms: [.macOS(.v15)],
  targets: [
    .executableTarget(name: "glass", resources: [.copy("Shaders/Trace.metal")]),
    .testTarget(name: "glassTests", dependencies: ["glass"]),
  ]
)
