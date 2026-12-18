// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Margin",
  platforms: [.macOS(.v14)],
  targets: [
    .target(name: "MarginCore"),
    .executableTarget(name: "Margin", dependencies: ["MarginCore"]),
    // For developers only: makes the copies that Scripts/verify_export.py reads.
    // Scripts/build-app.sh never puts it in the app.
    .executableTarget(name: "export-check", dependencies: ["MarginCore"]),
    .testTarget(name: "MarginCoreTests", dependencies: ["MarginCore"]),
  ],
  swiftLanguageModes: [.v6]
)
