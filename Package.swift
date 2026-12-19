// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Margin",
  platforms: [.macOS(.v14)],
  targets: [
    .target(name: "MarginCore"),
    .target(
      name: "MarginUI", exclude: [".swift-format"], resources: [.copy("Fonts")]),
    .target(name: "MarginApp", dependencies: ["MarginCore", "MarginUI"]),
    .executableTarget(name: "Margin", dependencies: ["MarginApp"]),

    // For developers only. Scripts/build-app.sh never puts any of these in the app.
    //
    // Makes the copies that Scripts/verify_export.py reads.
    .executableTarget(name: "export-check", dependencies: ["MarginCore"]),
    // Draws every view to PNG files without opening a window.
    .executableTarget(name: "ui-gallery", dependencies: ["MarginUI"], exclude: [".swift-format"]),
    // Made-up documents, and a hand that works the real window without a person.
    .target(name: "DeskKit", dependencies: ["MarginApp", "MarginCore", "MarginUI"]),
    // Uses that hand to do whole jobs, to measure and to make pictures of the window.
    .executableTarget(name: "desk-check", dependencies: ["DeskKit"]),

    .testTarget(name: "MarginCoreTests", dependencies: ["MarginCore"]),
    .testTarget(name: "MarginUITests", dependencies: ["MarginUI"], exclude: [".swift-format"]),
    .testTarget(name: "MarginAppTests", dependencies: ["DeskKit", "MarginApp"]),
  ],
  swiftLanguageModes: [.v6]
)
