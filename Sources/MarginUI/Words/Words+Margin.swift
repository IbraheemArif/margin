import Foundation

extension Words {
  static let englishMargin = Margin(
    margin: "Margin",
    use: "Use",
    today: "Today",
    putBack: "Put back",
    useNamed: { "Use \($0) for \($1)" },
    saveNamed: { "Keep \($0) for other forms" },
    othersNamed: { "Others you kept for \($0)" },
    putBackNamed: { "Put back \($0)" },
    fromDetails: { "\($0), from your details" },
    save: "Keep",
    saveForLater: "Keep it for other forms?",
    savedForLater: "Kept for other forms.",
    kept: { "\($0) kept" },
    savedIsFull: { "You have kept \($0) of these. Delete one to keep another." },
    others: "Others you kept",
    editDetails: "Edit your details…",
    goThrough: { $0 == 1 ? "Go to it" : "Go through \($0) blanks" },
    useTheRest: "Use all the rest",
    stop: "Stop",
    returnUses: "Return uses it. Tab goes on without it.",
    typeThenReturn: "Type, then press Return.",
    returnGoesOn: "Return goes on.",
    typeThenTab: "Type, then press Tab.",
    tabGoesOn: "Tab goes on.",
    spaceTicks: "Space ticks, Return goes on.",
    onlySignatureLeft: "Only your signature is left",
    deleteLeavesEmpty: "Delete leaves it empty.",
    spaceSigns: "Space signs.",
    isLineToSign: "This is the line to sign.",
    goOn: "Next",
    goOnKey: "Tab",
    useInstead: { "Use “\($0)”" },
    leaveEmpty: "Leave empty",
    leaveEmptyNamed: { "Leave \($0) empty" },
    useKey: "Return",
    leaveEmptyKey: "Delete",
    progress: { "\($0) of \($1)" },
    stopSaid: { "\($0), \($1), \($2) of \($3)" },
    box: { "\($0), box \($1) of \($2), \($3 ? "ticked" : "not ticked")" },
    said: { [$0, $1].filter { !$0.isEmpty }.map { $0.hasSuffix(".") ? $0 : $0 + "." }.joined(separator: " ") },
    detailsFit: { known, left in
      if known == 0 { return left == 1 ? "This only you can answer." : "These only you can answer." }
      return left == 1
        ? "Your details fit it."
        : known < left
          ? "Your details fit \(spelled(known)) of them." : "Your details fit all of them."
    },
    signatureIsMissing: { $0 == 1 ? "Your signature is missing." : "Your signatures are missing." },
    signAll: { count, hasDates, hasBegun, names in
      (hasDates ? "Sign and date" : "Sign")
        + (hasBegun ? " the other \(count == 1 ? "one" : "\(count)")" : count == 1 ? "" : " all \(count)")
        + (names.isEmpty ? "" : " as \(all(names))")
    },
    sign: "Sign",
    signHere: { "\(people($0)) sign\u{a0}here." },
    notAllNamed: "Not every line says who signs.",
    linesFor: { count, party, hasBegun in
      hasBegun ? "\(count) more for \(shortened(role: party))." : "All \(count) are for \(shortened(role: party))."
    },
    asSigner: { names in
      let short = all(names.map { shortened(role: $0) })
      return "As \(short)\(short.hasSuffix("…") ? "" : ".")"
    },
    stayEmpty: { "\(people($0)) \($0.count == 1 ? "stays" : "stay")\u{a0}empty." },
    leftToFill: { count in
      switch count {
      case ...0: "Ready to send"
      case 1: "One thing left"
      default: "\(spelled(count, capital: true)) left to fill"
      }
    },
    nextHint: "Press Tab to go to the next one.",
    oneHint: "Press Tab to go to it.",
    held: { areas, pages in
      // Both together have one line, with no room for verbs.
      held(areas, pages, saysAre: areas == 0 || pages == 0).map { $0 + "." }
    },
    heldInShort: { areas, pages in held(areas, pages, saysAre: false) },
    heldAndFound: { areas, pages in
      let left = pages > 0 ? ", \(spelled(pages)) \(pages == 1 ? "page" : "pages") left out" : ""
      return Hiding.areBlack(areas) + left + ". Read it again."
    },
    heldPage: "A page",
    done: { isSigned, leftEmpty in
      leftEmpty > 0
        ? "Filled in, \(spelled(leftEmpty)) left empty."
        : isSigned ? "Filled in and signed." : "Everything is filled in."
    },
    stillEmpty: { "\(spelled($0, capital: true)) line\($0 == 1 ? "" : "s") still empty" },
    maybeNothing: { $0 == 1 ? "It may not need anything." : "They may not need anything." },
    looksForBlanks: "Looking for blanks…",
    noBlanks: "No blanks found",
    clickToWrite: "Click on the page where you want to write.",
    writeHere: "Click beside a line to write a note. Only\u{a0}you\u{a0}see\u{a0}it.",
    position: { $1 == 1 ? "One page" : "Page \($0) of \($1)" },
    above: { "\($0) more above" },
    below: { "\($0) more below" },
    further: { place in place.map { "On \($0)" } ?? "Further down" },
    waiting: "waiting",
    beingFilled: "being filled",
    blackedOut: "blacked out",
    leftOut: "left out",
    goHint: "Goes to it on the page.",
    ignore: "Not needed",
    chosen: { $0 == 1 ? "One blank chosen" : "\(spelled($0, capital: true)) blanks chosen" },
    notCountedAnyMore: { $0 == 1 ? "It won’t be counted any more." : "They won’t be counted any more." },
    markNotNeeded: "Mark as not needed",
    notNeeded: "Not needed",
    choose: "Choose",
    chooseAll: "Choose all",
    cancel: "Cancel")

  /// *Tenant, Landlord and Witness*. Of more than three only the first two are named.
  private static func people(_ names: [String]) -> String {
    let first = names.prefix(names.count > 3 ? 2 : 3)
    // Three lines are as many as there are in the margin.
    let isLong = first.reduce(0) { $0 + $1.count } > 86
    let named = first.map { shortened(role: $0, to: isLong ? 28 : 48) }
    let text = all(names.count > 3 ? named + ["\(names.count - 2) others"] : named)
    return text.prefix(1).uppercased() + text.dropFirst()
  }

  /// What somebody is stands at the beginning, and the rest says whose or of what.
  private static func shortened(role: String, to most: Int = 48) -> String {
    guard role.count > most else { return role }
    var words = role.prefix(most).split(separator: " ")
    // The last one is cut through, and nothing ends with `of the`.
    if words.count > 1 { words.removeLast() }
    while words.count > 1, let last = words.last, last.count < 4 { words.removeLast() }
    return words.joined(separator: " ") + "…"
  }

  /// What is blacked out, and how many pages are left out. Nil if nothing is.
  private static func held(_ areas: Int, _ pages: Int, saysAre: Bool) -> String? {
    func part(_ count: Int, _ one: String, _ name: String, _ what: String) -> String? {
      guard count > 0 else { return nil }
      let verb = saysAre ? (count == 1 ? " is" : " are") : ""
      return (count == 1 ? one : spelled(count)) + " \(name)\(count == 1 ? "" : "s")\(verb) \(what)"
    }
    let parts = [part(areas, "one", "area", "blacked out"), part(pages, "a", "page", "left out")].compactMap { $0 }
    guard !parts.isEmpty else { return nil }
    let all = parts.joined(separator: ", ")
    return all.prefix(1).uppercased() + all.dropFirst()
  }
}
