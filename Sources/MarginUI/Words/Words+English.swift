import Foundation

extension Words {
  /// Canadian English.
  public static let english = Words(
    bar: Bar(
      kept: "Kept on this Mac",
      keeping: "Keeping…",
      notKept: "Not kept yet",
      keptForNow: "Kept until you quit",
      send: "Send a copy",
      find: "Find",
      findInDocument: "Find in this document",
      next: "Next",
      previous: "Previous",
      closeFind: "Close find",
      count: { "\($0) of \($1)" },
      nothingFound: "Not found",
      looking: "Looking",
      zoom: "Zoom",
      zoomHelp: "Click for sizes, drag, or type a number",
      fitWidth: "Fit the width",
      fitPage: "Fit the page",
      actualSize: "Actual size",
      typeNumber: "Type a number…"),
    tray: Tray(
      tools: "Tools",
      draw: "Draw",
      text: "Text",
      fill: "Fill",
      sign: "Sign",
      blackOut: "Black out",
      pen: "Pen",
      highlighter: "Highlighter",
      arrow: "Arrow",
      box: "Box",
      circle: "Circle",
      shape: "Shape",
      width: "Width",
      thin: "Thin",
      medium: "Medium",
      thick: "Thick",
      colour: "Colour",
      rust: "Rust",
      blue: "Blue",
      black: "Black",
      yellow: "Yellow",
      size: "Size",
      smaller: "Smaller",
      larger: "Larger",
      points: { "\($0) pt" },
      wordsOnly: "Words",
      wordsHelp: "Cover whole words",
      area: "Area",
      areaHelp: "Cover any part of the page",
      options: { "Options for \($0)" }),
    pages: Pages(
      pages: "Pages",
      page: { "Page \($0)" },
      current: "current page",
      drawing: "not drawn yet",
      moveUp: "Move up",
      moveDown: "Move down",
      carried: { $0 == 1 ? "1 page" : "\($0) pages" }),
    margin: Margin(
      margin: "Margin",
      use: "Use",
      putBack: "Put back",
      useNamed: { "Use \($0)" },
      putBackNamed: { "Put back \($0)" },
      fromDetails: { "\($0), from your details" },
      leftToFill: { count in
        switch count {
        case ...0: "Ready to send"
        case 1: "One thing left"
        default: "\(spelled(count, capital: true)) left to fill"
        }
      },
      nextHint: "Press Tab to go to the next one.",
      oneHint: "Press Tab to go to it.",
      held: { details, pages in
        let parts = [
          details > 0 ? "\(spelled(details, capital: false)) \(details == 1 ? "detail" : "details")" : nil,
          pages > 0 ? "\(pages == 1 ? "a" : spelled(pages, capital: false)) \(pages == 1 ? "page" : "pages")" : nil,
        ].compactMap { $0 }
        guard !parts.isEmpty else { return nil }
        let sentence = "\(parts.joined(separator: " and ")) \(details + pages == 1 ? "is" : "are") held back."
        return sentence.prefix(1).uppercased() + sentence.dropFirst()
      },
      ready: "Nothing is waiting for you.",
      above: { "\($0) more above" },
      below: { "\($0) more below" },
      further: { place in place.map { "Further down, \($0)" } ?? "Further down" },
      waiting: "waiting",
      beingFilled: "being filled",
      heldBack: "held back",
      goHint: "Goes to it on the page."),
    look: Look(
      title: "One last look.",
      workingTitle: "One last look.",
      attentionTitle: "Look at this first.",
      failedTitle: "No copy was made.",
      ready: "This is what is in the copy. Yours stays as it is.",
      working: "Making the copy and reading it back.",
      send: "Send",
      sendAnyway: "Send anyway",
      save: "Save…",
      tryAgain: "Try again",
      goBack: "Go back",
      needsLook: "needs a look"),
    signature: Signature(
      title: "Sign once.",
      explanation: "Draw your name with one finger on the trackpad. Press any key when you are done.",
      finished: "Keep it, or clear it and draw it again.",
      clear: "Clear",
      keep: "Keep this one",
      pad: "Signature",
      emptyPad: "empty",
      drawn: { $0 == 1 ? "1 stroke" : "\($0) strokes" },
      kept: "Or use one you kept",
      keptName: { "Signature \($0)" },
      delete: "Delete",
      noneKept: "No signature yet",
      noneKeptDetail: "The first time you sign, it is kept here for the next time.",
      new: "Draw a new one"),
    password: Password(
      title: "This PDF is locked.",
      explanation: "Type its password to open it. It isn’t kept.",
      wrong: "That password doesn’t open it. Check it and try again.",
      field: "Password",
      open: "Open"),
    empty: Empty(
      headline: ["What needs", "doing?"],
      explanation: "Open a PDF, or drop one anywhere in this window. A photo of a page works too.",
      open: "Open a PDF",
      openKey: "⌘O",
      drop: "Let go to open it.",
      recents: "Recent documents",
      emptyPlace: "Drop a PDF here"),
    details: Details(
      title: "Your details.",
      explanation: "Offered when a blank asks for one. They stay on this Mac.",
      name: "Your name",
      phone: "Phone",
      email: "Email",
      address: "Address",
      city: "City",
      postcode: "Postcode",
      birthDate: "Date of birth"),
    settings: Settings(
      settings: "Settings",
      details: "Your details",
      signatures: "Signatures",
      signaturesExplanation: "Click a line on a page and one of these sits on it.",
      kept: "Kept on this Mac",
      keptExplanation:
        "Your work is kept apart from your PDFs, never inside them, and locked with a key on this Mac.",
      keptForNowExplanation:
        "What was saved can’t be opened right now. What you do is kept only until you quit, and nothing is written down.",
      nothingKept: "Nothing is kept",
      nothingKeptDetail: "When you work on a PDF, it is listed here.",
      forget: "Forget",
      forgetNamed: { "Forget \($0)" },
      forgetEverything: "Forget everything…",
      everythingSummary: { documents, signatures, details in
        let parts = keptParts(documents: documents, signatures: signatures, details: details)
        return parts.isEmpty ? "Nothing is kept." : parts.joined(separator: ", ")
      },
      forgetQuestion: { "Forget \($0)?" },
      forgetDocumentGoes: [
        "What you filled in, drew and signed on it",
        "What you held back from it",
        "Its place in your recent documents",
      ],
      forgetDocumentStays: { isOpen in
        "The PDF itself stays where it is\(isOpen ? ", and is closed here" : ""). This can’t be undone."
      },
      everythingQuestion: "Forget everything?",
      everythingGoes: { documents, signatures, details in
        var goes: [String] = []
        if documents > 0 { goes.append("Your work on \(documents) \(documents == 1 ? "document" : "documents")") }
        if signatures > 0 { goes.append(signatures == 1 ? "Your signature" : "Your \(signatures) signatures") }
        if details > 0 { goes.append("Your details") }
        return goes
      },
      everythingStays: { open in
        let closes =
          open == 0 ? "" : " \(open == 1 ? "The document that is open is" : "The \(open) open documents are") closed."
        return "Your PDFs and the copies you saved stay where they are.\(closes) This can’t be undone."
      },
      goes: "This goes:"),
    keeping: .english,
    general: General(
      cancel: "Cancel",
      close: "Close",
      done: "Done",
      withKey: { "\($0) (\($1))" },
      message: "Message",
      problem: "Problem",
      question: "Question"))

  private static func keptParts(documents: Int, signatures: Int, details: Int) -> [String] {
    [
      documents > 0 ? "\(documents) \(documents == 1 ? "document" : "documents")" : nil,
      signatures > 0 ? "\(signatures) \(signatures == 1 ? "signature" : "signatures")" : nil,
      details > 0 ? "your details" : nil,
    ].compactMap { $0 }
  }

  /// Small numbers are words, as they would be in a letter.
  private static func spelled(_ number: Int, capital: Bool) -> String {
    guard (0...20).contains(number) else { return String(number) }
    let formatter = NumberFormatter()
    formatter.locale = Locale(identifier: "en_CA")
    formatter.numberStyle = .spellOut
    let word = formatter.string(from: NSNumber(value: number)) ?? String(number)
    return capital ? word.prefix(1).uppercased() + word.dropFirst() : word
  }
}
