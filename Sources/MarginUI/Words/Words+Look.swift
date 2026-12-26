import Foundation

extension Words {
  static let englishLook = Look(
    title: "One last look.",
    workingTitle: "One last look.",
    attentionTitle: "Look at this first.",
    failedTitle: "No copy was made.",
    cannotBeMade: "No copy can be made like this.",
    ready: "This is what is in the copy. Yours stays as it is.",
    working: "Making the copy and reading it back.",
    progress: { progress in
      let page = "page \(progress.page) of \(progress.count)"
      return switch progress.step {
      case .finding: "Checking \(page)."
      case .making: "Making \(page)."
      case .reading: "Reading \(page) back."
      }
    },
    signedAs: { pages, names in names.isEmpty ? pages : keepingLastTwo("\(pages), as \(all(names))") },
    notSigned: { names, more in
      let open = more.map { party, count in "\(count) more" + (party.map { " for \($0)" } ?? "") }
      let everything = names + open
      guard everything.count > 3 else { return keepingLastTwo("Not signed: " + everything.joined(separator: ", ")) }
      // The rest is counted by its lines, one for each party that is somebody else.
      let rest = max(names.count - 2, 0) + more.dropFirst(max(2 - names.count, 0)).reduce(0) { $0 + $1.count }
      return keepingLastTwo("Not signed: \(everything[0]), \(everything[1]), \(rest) more")
    },
    canStill: { aim, left in
      let can =
        switch aim {
        case .send: "send"
        case .save: "save"
        case .print: "print"
        }
      return "\(left). You can still \(can) it."
    },
    notSaved: "It wasn’t saved.",
    nameNotSaved: { "“\($0)” wasn’t saved." },
    notSent: "It wasn’t sent.",
    savingTitle: "Saving the copy.",
    saving: "This can take a moment. If you go back meanwhile, it goes on.",
    saved: { "Saved as “\($0)”." },
    send: "Send",
    sendAnyway: "Send anyway",
    save: "Save…",
    print: "Print…",
    printAnyway: "Print anyway",
    tryAgain: "Try again",
    goBack: "Go back",
    needsLook: "needs a look",
    blackedOut: "Blacked out",
    areas: { $0 == 0 ? "Nothing" : Hiding.areas($0) },
    leftOut: "Left out",
    alsoWritten: "Also written",
    alsoWrittenMessage: { text, pages in
      let what = text.map { "“\($0)” is blacked out" } ?? "Some things are blacked out"
      let (says, it) = (pages.count == 1 ? "says" : "say", text == nil ? "them" : "it")
      return "\(what), but \(list(pages)) still \(says) \(it). Go back to black \(it) out there too, or leave \(it)."
    },
    alsoWrittenPart: { part, pages in
      let (where_, says) = (list(pages), pages.count == 1 ? "says" : "say")
      return
        "\(where_.prefix(1).uppercased() + where_.dropFirst()) still \(says) “\(part)”, a part of what you blacked out. "
        + "Go back to black it out there too, or leave it."
    },
    behind: Behind(
      row: "Stays behind",
      links: "links",
      contents: "contents",
      comments: "comments",
      fields: "fields",
      attachments: "attachments",
      signature: "digital signature",
      password: "password"),
    part: { name, pages in
      guard !pages.isEmpty else { return name }
      // A name with more numbers than that says less than how many there are.
      guard PickedNumbers.rows(of: pages).count < 7 else { return "\(name), \(pages.count) pages" }
      return "\(name), page\(pages.count == 1 ? "" : "s") \(PickedNumbers.text(of: pages, dash: "–"))"
    },
    nameless: "Document",
    nameSays: { "The name of the file says \(names($0)). The copy goes out as:" },
    nameStillSays: { "This name says \(names($0)), which is blacked out." },
    nameOfCopy: "Name of the copy",
    notRead: { pages, leftOut in
      let which = [pages.isEmpty ? nil : list(pages), leftOut ? "a page you left out" : nil].compactMap { $0 }
        .joined(separator: " and ")
      return "\(which.prefix(1).uppercased() + which.dropFirst()) couldn’t be read, so nobody looked there."
    },
    staysHere: { pages in
      "Something you blacked out can still be read on \(list(pages)), so no \(pages.count == 1 ? "file was" : "files were") made."
    },
    lookAtIt: "Look…",
    show: "Show")

  static let englishSaving = Saving(
    format: "Format:",
    formats: { ["pdf": "PDF", "png": "PNG pictures", "jpeg": "JPEG pictures", "heic": "HEIC pictures"][$0] ?? $0 },
    size: "Size:",
    sizes: { ["whole": "As it is", "smaller": "Smaller", "smallest": "Smallest"][$0] ?? $0 },
    notSmaller: { "\($0): can’t get any smaller" },
    password: "Password:",
    noPassword: "None",
    passwordAgain: "Once more:",
    passwordHint: "The file can only be opened with it. Nobody can bring it back, so write it down.",
    passwordsDiffer: "The two passwords aren’t the same. Type both again.",
    sharpness: "Sharpness:",
    forScreen: "For the screen",
    usual: "Good",
    forPrint: "For printing",
    inFolder: { "\($0) pictures, in a folder with this name." })

  /// What somebody typed may be of any length.
  private static func inShort(_ typed: String) -> String { typed.count > 14 ? typed.prefix(12) + "…" : typed }

  static let englishPicking = Picking(
    tool: "Pick pages", toolHelp: "Pick pages for a new PDF",
    hint: "Click the pages that go into the new PDF. Your document stays as it is.",
    question: "Which pages go into the new PDF?", numbers: "Page numbers", numbersHint: "Or type them: 1-3, 7-9",
    problem: { problem, count in
      switch problem {
      case .unreadable(let part): "“\(inShort(part))” isn’t a page number."
      case .missing where count == 1: "There is only one page."
      case .missing(let part):
        "There is no page \(inShort(part)). "
          + (part.allSatisfy { $0.wholeNumberValue == 0 } ? "The first one is 1." : "The last one is \(count).")
      }
    },
    all: "All", none: "None",
    count: { count, leftOut in
      let pages = count == 0 ? "No page picked yet" : count == 1 ? "1 page" : "\(count) pages"
      return leftOut.isEmpty
        ? pages
        : leftOut.count == count
          ? "\(pages), which you left out" : "\(pages), with \(list(leftOut)) that you left out"
    },
    name: "Name of the new PDF", save: "Save as PDF…", send: "Send…", saved: { "Saved: “\($0)”" },
    sent: { "Sent: “\($0)”" }, leftOut: { "\($0), left out" }, picked: "picked")

  static let englishSplitting = Splitting(
    split: "Split…", button: "Split", byChapter: { "By chapter (\($0) files)" },
    every: { $0 == 1 ? "Every page (\($1) files)" : "Every \($0) pages (\($1) files)" },
    working: "Splitting", workingOn: { "Making file \($0) of \($1)" },
    workingAgain: { "Making the files again: \($0) of \($1)" }, blackedOut: "Something was blacked out.",
    pagesChanged: "The pages were changed.",
    done: { "Split into \($0) files." }, inFolder: { "They are in the folder “\($0)”." },
    failed: "It wasn’t split.", onlyOneFile: "What is left would be only one file.",
    renamed: "Their names leave out what is blacked out.",
    someAreThere: { "\(names($0)) \($0.count == 1 ? "is" : "are") in the folder “\($1)” all the same." },
    stillSays: { "A word you blacked out can still be read in \(list($0, of: "part"))." },
    nothingYet: "No file was made yet. Black it out there too, or leave it.", splitAnyway: "Split anyway",
    copyTable: "Copy as Table",
    tableCopied: "Copied as a table. Paste it into Numbers or Excel.")

  /// No word stands alone on the last line.
  private static func keepingLastTwo(_ text: String) -> String {
    guard let gap = text.lastIndex(of: " ") else { return text }
    return text.replacingCharacters(in: gap...gap, with: "\u{a0}")
  }
}

extension Words.Look {
  /// Of several boxes one was to be ticked, and none is.
  public var unanswered: @Sendable (_ count: Int) -> String {
    { $0 == 1 ? "One question has no answer" : "\($0) questions have no answer" }
  }
}
