import Foundation

extension Words {
  static let englishEmpty = Empty(
    headline: ["What needs", "doing?"],
    explanation: "Drop a PDF here. A photo of a page works too.",
    open: "Open a PDF",
    openKey: "⌘O",
    newHere: "New here?",
    practiceLine: "This library card is made up. Fill it in, sign it and black something out.",
    practice: "Try it on a made-up form",
    drop: "Let go to open it.",
    opening: { "Opening “\($0)”" },
    recents: "Continue with")
}
