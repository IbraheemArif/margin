import Foundation

extension Words {
  static let englishSignature = Signature(
    title: "Your signature.",
    anotherTitle: "Another signature.",
    explanation: "Press and write your name on the line, as with a pen.",
    fingerExplanation: "Write with one finger on the trackpad. Press it, or any key, to stop.",
    eraserExplanation: "Press and rub out what went wrong.",
    goesOnLine: { "It goes on the line on page \($0), and is \(keptFor($1))." },
    goesOnPage: { "It goes on page \($0), and is \(keptFor($1))." },
    goesOnLines: { "It goes on your \($0) lines, and is \(keptFor($1))." },
    isKept: { "It is \(keptFor($0))." },
    full: { "You have \($0) signatures. Delete one to keep another." },
    useFinger: "Write with a finger",
    cancel: "Cancel",
    clear: "Clear",
    write: "Pen",
    erase: "Eraser",
    inHand: "In hand",
    undo: "Undo",
    signWithThis: "Sign with this",
    keep: "Keep",
    pad: "Signature",
    emptyPad: "empty",
    drawn: { $0 == 1 ? "1 stroke" : "\($0) strokes" },
    orNew: "Or write a new one",
    keptName: { "Signature \($0)" },
    delete: "Delete",
    first: "Draw a signature",
    noneKeptDetail: "None yet. The first one you draw is kept here for the next time.",
    noneKeptForNowDetail: "None yet. The first one you draw is kept here until you quit.",
    new: "Draw a new one",
    inUse: "Your signature",
    drawName: "Draw your name…",
    another: "Another signature…",
    whoSigns: "Who signs here?",
    lineSays: { "The line says \($0)." },
    lineIsFor: { "This line is for the \($0). The one you signed last is the \($1)’s." },
    signedNextToIt: { side in
      let line =
        switch side {
        case .above: "the line above"
        case .below: "the line below"
        case .beside: "the line beside it"
        }
      return "You signed \(line) with this one."
    },
    signedUnread: { "Page \($0) is signed already, and margin. is still reading it." },
    place: { place in
      let pages = list(place.pages)
      return place.name.map { "\($0), \(pages)" } ?? pages.prefix(1).uppercased() + pages.dropFirst()
    },
    choice: { places in
      guard !places.isEmpty else { return "Signature, not in this document yet" }
      let all = places.map { place in
        let pages = list(place.pages)
        return place.name.map { "at \($0), \(pages)" } ?? "on \(pages)"
      }
      return "Signature, " + all.joined(separator: ", ")
    },
    choiceHint: "Signs the line with it.",
    drawAnother: "Draw another",
    moreBelow: "More below")

  private static func keptFor(_ lasts: Bool) -> String {
    lasts ? "kept on this Mac for the next time" : "kept here until you quit"
  }

  static let englishPassword = Password(
    title: "This PDF is locked.",
    explanation: "Type its password to open it. It isn’t kept.",
    wrong: "That password doesn’t open it. Check it and try again.",
    field: "Password",
    open: "Open")
}
