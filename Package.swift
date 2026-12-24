// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Margin",
  platforms: [.macOS(.v14)],
  targets: [
    // Catches what PDFKit throws, which Swift can't.
    .target(name: "ExceptionGuard"),
    .target(name: "MarginCore", dependencies: ["ExceptionGuard"]),
    .target(name: "MarginUI", resources: [.copy("Fonts")]),
    // Keeps a person's work, details and signatures, encrypted on this Mac.
    .target(name: "PrivateStore"),
    // Finds the places on a page where someone is meant to write.
    .target(name: "FormReading"),
    .target(name: "MarginApp", dependencies: ["FormReading", "MarginCore", "MarginUI", "PrivateStore"]),
    .executableTarget(name: "Margin", dependencies: ["MarginApp"]),

    // For developers only. Scripts/build-app.sh never puts any of these in the app.
    //
    // Makes the copies that Scripts/verify_export.py reads.
    .executableTarget(name: "export-check", dependencies: ["MarginCore"]),
    // Draws every view to PNG files without opening a window.
    .executableTarget(name: "ui-gallery", dependencies: ["MarginUI"]),
    // Made-up documents, and a hand that works the real window without a person.
    .target(name: "DeskKit", dependencies: ["MarginApp", "MarginCore", "MarginUI", "PrivateStore"]),
    // Uses that hand to do whole jobs, to measure and to make pictures of the window.
    .executableTarget(name: "desk-check", dependencies: ["DeskKit", "PrivateStore"]),
    // A room in which one person after another works the app by looking at pictures of the screen and having one hand.
    .executableTarget(
      name: "desk-room", dependencies: ["DeskKit", "MarginApp", "MarginCore", "MarginUI", "PrivateStore"]),
    // The process that the tests of the store kill half way through a save, and its measurements.
    .executableTarget(name: "store-check", dependencies: ["PrivateStore"]),

    // Asks macOS for the first font before any test does.
    .target(name: "FirstFont", path: "Tests/FirstFont"),
    // What the tests say about marks and pages in a few words, and how quick the Mac is that they run on.
    .target(name: "TestSupport", dependencies: ["MarginCore"], path: "Tests/TestSupport"),
    .testTarget(
      name: "MarginCoreTests", dependencies: ["ExceptionGuard", "FirstFont", "MarginCore", "TestSupport"],
      exclude: ["Fixtures"]),
    .testTarget(name: "MarginUITests", dependencies: ["FirstFont", "MarginUI"]),
    .testTarget(
      name: "MarginAppTests",
      dependencies: ["DeskKit", "FirstFont", "MarginApp", "PrivateStore", "TestSupport", "desk-check"],
      exclude: ["Fixtures"]),
    // They open rooms as processes of their own, and talk to them as the people in them do.
    .testTarget(name: "DeskRoomTests", dependencies: ["DeskKit", "FirstFont", "desk-room"]),
    .testTarget(
      name: "PrivateStoreTests", dependencies: ["PrivateStore", "store-check"],
      exclude: ["Fixtures"]),
    // Each test here stands for something that went wrong once.
    .testTarget(name: "PrivateStoreAttack", dependencies: ["PrivateStore", "store-check"]),
  ],
  swiftLanguageModes: [.v6]
)
