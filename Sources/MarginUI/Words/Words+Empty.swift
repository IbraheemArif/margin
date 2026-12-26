import Foundation

extension Words {
  static let englishEmpty = Empty(
    headline: ["What needs", "doing?"],
    explanation: "Drop a PDF here. A photo of a page works too.",
    open: "Open a PDF",
    openKey: "⌘O",
    newHere: "New here?",
    practiceLine: "A practice form. Fill it in, sign it, black something out. It isn’t real, and nothing is sent.",
    practice: "Try the practice form",
    drop: "Let go to open it.",
    opening: { "Opening “\($0)”" },
    recents: "Continue with")
}

extension Words.Empty {
  /// What the practice form is called once it is there.
  public var practiceName: String { "Practice form" }

  // On the sign at the end of a row, and on a right click.
  public var more: @Sendable (_ document: String) -> String { { "More about “\($0)”" } }
  public var openRecent: String { "Open" }
  public var showInFinder: String { "Show in Finder" }
  public var forgetRecent: String { "Forget This Document…" }
  /// In place of how a document stands.
  public var cannotBeFound: String { "Can’t be found" }
}
