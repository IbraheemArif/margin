import Foundation

extension Words {
  static let englishSignature = Signature(
    title: "Sign once.",
    explanation: "Hold the button down and write your name on the line.",
    fingerExplanation: "Write with one finger on the trackpad. Press it, or any key, to stop.",
    finished: "Keep it, or rub out small mistakes with the eraser.",
    full: { "You have \($0) signatures. Delete one to keep another." },
    useFinger: "Write with a finger",
    useMouse: "Use the pointer",
    cancel: "Cancel",
    clear: "Clear",
    erase: "Eraser",
    write: "Pen",
    undo: "Undo",
    eraserExplanation: "Hold the button down and rub out what went wrong. Press Pen to write again.",
    keep: "Keep this one",
    pad: "Signature",
    emptyPad: "empty",
    drawn: { $0 == 1 ? "1 stroke" : "\($0) strokes" },
    kept: "Or use one you kept",
    keptName: { "Signature \($0)" },
    delete: "Delete",
    noneKept: "No signature yet",
    noneKeptDetail: "The first time you sign, it is kept here for the next time.",
    noneKeptForNowDetail: "The first time you sign, it is kept here until you quit.",
    new: "Draw a new one",
    inUse: "Your signature",
    drawName: "Draw your name…",
    another: "Another…")

  static let englishPassword = Password(
    title: "This PDF is locked.",
    explanation: "Type its password to open it. It isn’t kept.",
    wrong: "That password doesn’t open it. Check it and try again.",
    field: "Password",
    open: "Open")
}
