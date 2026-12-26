import AppKit
import MarginCore
import MarginUI
import PrivateStore
import os

/// Something to say in a window, and what its buttons do.
struct Notice {
  var message: MarginMessage
  var onAnswer: @MainActor (MarginMessage.Answer) -> Void = { _ in }
  var onClose: @MainActor () -> Void = {}
  /// A copy or saved work isn't what somebody takes it for. That comes before anything else, and is never left out.
  var isDanger = false
  /// It is about the document in the window, and goes with it.
  var isOfDocument = false
  /// The place in the document that its button goes to.
  var place: (page: Page.ID, area: CGRect?)?
  /// The empty window has room of its own for this, and says it in these words.
  var atHome: Words.Saying?
  /// How many were said before it.
  var order = 0
  /// And not only about the file that was to be opened in this window, or is open there.
  var isAboutEverything: Bool { !isOfDocument && !message.id.hasPrefix(Self.opening) }
  /// How the names of all messages begin that are about opening a file.
  static let opening = "opening"
  /// The name of the one that says that the store doesn't open.
  static let store = "store"
  /// And of the one about work that is in no window any more and isn't safe.
  static let leftBehind = "left behind"

  init(
    _ saying: Words.Saying, _ kind: MarginMessage.Kind = .problem, id: String = UUID().uuidString,
    button: String? = nil, other: String? = nil, isDanger: Bool = false,
    onAnswer: @escaping @MainActor (MarginMessage.Answer) -> Void = { _ in }
  ) {
    message = MarginMessage(
      id: id, kind: kind, title: saying.title, detail: saying.detail, action: button,
      otherAction: other)
    self.isDanger = isDanger
    self.onAnswer = onAnswer
  }
}

extension Notice {
  init(_ message: MarginMessage, onAnswer: @escaping @MainActor (MarginMessage.Answer) -> Void = { _ in }) {
    (self.message, self.onAnswer) = (message, onAnswer)
  }

  /// Something takes a while, and *Cancel* really stops it.
  ///
  /// - Parameter progress: How much of it is done, from 0 to 1, if anybody knows.
  static func working(
    _ title: String, id: String, progress: Double? = nil, onCancel: @escaping @MainActor () -> Void
  ) -> Notice {
    var notice = Notice(MarginMessage(id: id, kind: .lasting, title: title, progress: progress))
    notice.onClose = onCancel
    return notice
  }
}

private var words: Words.Keeping { Words.current.keeping }

extension Notice {
  /// A file can't be shown, so there is nothing of it in any window.
  static func notOpened(_ file: URL, _ error: any Error) -> Notice {
    Notice(
      Words.Saying("“\(file.title)” can’t be opened.", error.localizedDescription),
      id: opening + file.path)
  }

  /// The store doesn't open, and everything is kept in memory until it does.
  ///
  /// - Parameter stay: Somebody was asked whether to put the old work aside, and would rather not. It is said again then.
  static func storeIsClosed(
    _ error: any Error, stay: @escaping @MainActor () -> Void = {},
    open: @escaping @MainActor (PrivateStore.LostKey) -> Void
  ) -> Notice {
    let problem = error as? StoreProblem
    let isLost = problem == .keyMissing || problem == .keyDoesNotFit
    let reasons = words.reasons
    let reason =
      switch problem {
      case .keyDoesNotFit: reasons.keyDoesNotFit
      case .keyRefused: reasons.allowIt
      case .keychainFailed: reasons.macDoesNotAnswer
      case .diskFull: reasons.freeSpace
      default: reason(for: error)
      }
    let button = isLost ? words.putAside : problem == .madeByNewerVersion ? nil : words.tryAgain
    var notice = Notice(
      Words.Saying(words.closed, "\(words.closedMeans) \(reason)"), id: store, button: button, isDanger: true
    ) { _ in
      if !isLost { open(.explain) } else if Asking.mayPutAside() { open(.startAgain) } else { stay() }
    }
    notice.atHome = Words.Saying(words.stillHere, isLost ? reason : "\(words.stillHereMeans)\n\(reason)")
    return notice
  }

  /// - Parameter onAnswer: Keeps a document again that was forgotten while it was open, asks the Keychain once more, or
  ///   puts the key back. Everything else is tried again without anyone asking.
  static func notKept(
    _ error: any Error, id: String = "saving", onAnswer: @escaping @MainActor () -> Void = {}
  ) -> Notice {
    switch error as? StoreProblem {
    case .forgotten: Notice(words.forgotten, id: id, button: words.keepAgain, isDanger: true) { _ in onAnswer() }
    case .keyRefused:
      Notice(Words.Saying(words.unsaved, reason(for: error)), id: id, button: words.tryAgain, isDanger: true) { _ in
        onAnswer()
      }
    case .keyDoesNotFit:
      Notice(
        Words.Saying(words.unsaved, "\(reason(for: error)) \(words.putKeyBackMeans)"), id: id, button: words.putKeyBack,
        isDanger: true
      ) { _ in onAnswer() }
    default: Notice(Words.Saying(words.unsaved, "\(reason(for: error)) \(words.unsavedMeans)"), id: id, isDanger: true)
    }
  }

  /// What there is to say about work that was brought to another file or version, or that may not be the last there was.
  /// Nil if all of it is as it was.
  ///
  /// - Parameters:
  ///   - packet: The pages with it.
  ///   - isApart: Something was done here before, and is kept beside it now.
  static func brought(_ restored: RestoredWork, to packet: Packet, isApart: Bool) -> Notice? {
    let questions = words.questions
    var sayings: [Words.Saying] = []
    var check = Words.Check()
    if restored.mayBeOlder { sayings.append(questions.mayBeOlder) }
    if let fitted = restored.fitted {
      check = Self.check(fitted, in: packet)
      let hasAny = packet.pages.contains { !$0.marks.isEmpty || !$0.cutOff.isEmpty } || !packet.heldBack.isEmpty
      sayings.append(
        fitted.left > 0
          ? questions.broughtWithout(fitted.left, hasAny, check)
          : hasAny || fitted.lostHeld > 0 || fitted.lostBlack > 0 ? questions.brought(check) : questions.noMarks)
    }
    if !restored.lost.isEmpty {
      let names = restored.lost.filter { !$0.isEmpty }.map { URL(filePath: $0).title }
      sayings.append(questions.broughtWithoutFiles(names, restored.lost.count))
    }
    guard var first = sayings.first else { return isApart ? Notice(questions.keptApart, .notice) : nil }
    // Only one message can be seen, so the others follow the first one.
    let others = sayings.dropFirst().flatMap { [$0.title, $0.detail] } + (isApart ? [questions.keptApart.detail] : [])
    first.detail = ([first.detail] + others).compactMap { $0 }.joined(separator: " ")
    guard check.places > 0, let place = firstToCheck(restored.fitted, in: packet) else {
      return Notice(first, isDanger: true)
    }
    var notice = Notice(first, button: questions.showFirst, isDanger: true)
    notice.place = place
    return notice
  }

  /// Black and pages left out where they may not be meant, or everything that was brought if there is no such doubt.
  private static func check(_ fitted: RestoredWork.Fitted, in packet: Packet) -> Words.Check {
    func black(_ page: Page) -> Int { (page.marks + page.cutOff).count(where: \.isBlackout) }
    let doubtful = fitted.doubtfulBlack.compactMap { packet.page($0) }.map(black).reduce(0, +)
    let isDoubtful = doubtful + fitted.doubtfulHeld.count > 0
    let all = packet.pages.map { $0.marks.count }.reduce(0, +) + packet.heldPageCount
    return Words.Check(
      places: isDoubtful ? doubtful + fitted.doubtfulHeld.count : all,
      hasBlack: isDoubtful ? doubtful > 0 : packet.pages.contains { black($0) > 0 },
      hasHeld: isDoubtful ? !fitted.doubtfulHeld.isEmpty : packet.heldPageCount > 0,
      black: fitted.doubtfulBlack.compactMap { packet.index(of: $0) }.map { $0 + 1 }.sorted(),
      held: fitted.doubtfulHeld.map { $0 + 1 },
      lostHeld: fitted.lostHeld, lostBlack: fitted.lostBlack)
  }

  /// What is blacked out comes first.
  private static func firstToCheck(
    _ fitted: RestoredWork.Fitted?, in packet: Packet
  ) -> (page: Page.ID, area: CGRect?)? {
    let doubtful = Set(fitted?.doubtfulBlack ?? [])
    let pages = packet.pages.filter { doubtful.contains($0.id) } + packet.pages
    for isWanted in [{ $0.isBlackout }, { _ in true }] as [(Mark) -> Bool] {
      for page in pages { if let mark = page.marks.first(where: isWanted) { return (page.id, mark.frame) } }
    }
    return nil
  }

  /// The document is open, without the work that was done on it before.
  static func notRestored(
    _ error: any Error, tryAgain: @escaping @MainActor () -> Void = {}
  ) -> Notice {
    if error as? StoreProblem == .openElsewhere {
      return Notice(words.openInAnotherCopy, button: words.tryAgain, isDanger: true) { _ in tryAgain() }
    }
    return Notice(
      Words.Saying(words.notRestored, "\(reason(for: error)) \(words.notRestoredMeans)"),
      button: mayPass(error) ? words.tryAgain : nil, isDanger: true
    ) { _ in tryAgain() }
  }

  /// Whether trying again can help. What is damaged stays damaged.
  static func mayPass(_ error: any Error) -> Bool {
    switch error as? StoreProblem {
    case .busy, .diskFailed, .keyRefused, .keychainFailed, .diskFull, .readOnly, .storeReplaced: true
    default: false
    }
  }

  static func personNotRead(_ error: any Error) -> Notice {
    Notice(Words.Saying(words.personUnread, reason(for: error)), id: "person", isDanger: true)
  }

  static func personNotKept(_ error: any Error, askAgain: @escaping @MainActor () -> Void = {}) -> Notice {
    // Nobody can undo anything here, and what is too much was refused before. Another copy of the app may have added to
    // it meanwhile.
    if error as? StoreProblem == .tooLarge {
      return Notice(Words.Saying(words.unsaved, words.reasons.personTooLarge), id: "person", isDanger: true)
    }
    return notKept(error, id: "person", onAnswer: askAgain)
  }

  /// - Parameter tryAgain: Forgets the same once more.
  static func notForgotten(_ error: any Error, tryAgain: @escaping @MainActor () -> Void) -> Notice {
    guard case .partlyForgotten(_, let goesOn) = error as? StoreProblem else {
      return Notice(Words.Saying(words.notForgotten, reason(for: error)), isDanger: true)
    }
    let detail = goesOn ? "\(reason(for: error)) \(words.forgettingGoesOn)" : reason(for: error)
    return Notice(Words.Saying(words.partlyForgotten, detail), button: words.tryAgain, isDanger: true) { _ in tryAgain()
    }
  }

  static var storeWasReplaced: Notice { Notice(words.replaced, id: "replaced", isDanger: true) }

  /// Everything the store found at once, each thing that somebody can do something about in one sentence. What exactly it
  /// was goes into the log, where no name and no path is ever written.
  static func found(_ reports: [Report]) -> [Notice] {
    var findings: [Words.Finding: Bool] = [:]
    for report in reports {
      log.error("Found \(report.what.rawValue, privacy: .public): \(report.why.rawValue, privacy: .public)")
      guard let finding = finding(of: report) else { continue }
      findings[finding] = findings[finding] ?? false || report.isSetAside
    }
    return Words.Finding.allCases.compactMap { finding in
      findings[finding].map { Notice(words.found(finding, $0), id: "found \(finding)", isDanger: true) }
    }
  }

  private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "margin", category: "Store")

  /// Nil if nobody has to do anything: a key that was put back, a forgetting that was finished, and a note to forget
  /// everything that isn't from this app and that nobody followed.
  static func finding(of report: Report) -> Words.Finding? {
    if report.why == .asked || report.what == .key && report.why == .missing { return nil }
    if report.what == .request { return report.why == .unexpected ? nil : .notForgotten }
    if report.why == .unreachable { return .unread }
    if report.why == .newerVersion { return .newer }
    switch report.what {
    case .details, .signatures: return .person
    case .index: return .older
    case .document, .attachment, .everything, .key, .request:
      return !report.isSetAside && [.older, .unexpected].contains(report.why) ? .older : .workLost
    }
  }

  /// What went wrong and what to do about it, as one or two sentences that follow another.
  static func reason(for error: any Error) -> String {
    let reasons = words.reasons
    if error is TooSlow { return reasons.tooSlow }
    guard let problem = error as? StoreProblem else {
      switch error as? Problem {
      case .savedByNewerVersion: return reasons.newerVersion
      case .savedWorkDamaged, .unreadable: return reasons.damaged
      case .missingSource, .missingPicture: return reasons.addedFileMissing
      default: return error.localizedDescription
      }
    }
    return switch problem {
    case .keyMissing: reasons.keyMissing
    case .keyDoesNotFit: reasons.keyExchanged
    case .keyRefused: reasons.keyRefused
    case .keychainFailed: reasons.keychainFailed
    // It was sealed with the right key, so it isn't damaged. Only another version can have made it.
    case .madeByNewerVersion, .notUnderstood: reasons.newerVersion
    case .readOnly: reasons.readOnly
    case .diskFull: reasons.diskFull
    case .busy, .openElsewhere: reasons.busy
    case .diskFailed, .storeReplaced: reasons.diskFailed
    case .forgotten: [words.forgotten.title, words.forgotten.detail].compactMap { $0 }.joined(separator: " ")
    case .partlyForgotten(let why, _): reason(for: why)
    // Nobody is meant to see this one.
    case .closed: reasons.closed
    case .unreadable(let report):
      report.why == .unreachable
        ? reasons.diskFailed : report.why == .newerVersion ? reasons.newerVersion : reasons.damaged
    case .noSuchAttachment: reasons.addedFileMissing
    case .tooLarge: reasons.tooLarge
    case .cannotBeEncoded: reasons.unwritable
    case .noSuchDocument, .contentsChanged: reasons.damaged
    }
  }
}

extension Asking {
  /// The key of the old work is gone, and new work can only be kept without that.
  static func mayPutAside() -> Bool {
    if let answer { return answer(words.putAsideQuestion) }
    return alert(words.putAsideQuestion, words.putAsideNow).runModal() == .alertSecondButtonReturn
  }
}

extension WorkQuestion {
  /// Says that there is earlier work and shows nothing of it but the names of its files, and those only if there are
  /// several.
  func message(now: Date = .now) -> MarginMessage {
    let words = Words.current.keeping
    let questions = words.questions
    let title: String
    var detail = questions.freshLeaves
    switch self {
    case .changed: (title, detail) = (questions.changed, questions.changedMeans)
    case .inItsPlace: (title, detail) = (questions.inItsPlace, questions.inItsPlaceMeans)
    case .sameContents(let works):
      title =
        works.count == 1 ? questions.sameContents(words.day(works[0].changedAt, now)) : questions.sameContentsOften
    case .several(let works):
      title = works.count == 1 ? questions.before(words.day(works[0].changedAt, now)) : questions.beforeOften
    }
    let choices = works.count > 1 ? choices(now) : []
    var action = choices.isEmpty ? questions.carryOn : questions.carryOnWith
    if bringsMarks { action = questions.bringMarks }
    return MarginMessage(
      id: "question", kind: .question, title: title, detail: detail,
      action: isFreshFirst ? questions.startFresh : action, choices: choices,
      otherAction: isFreshFirst ? action : questions.startFresh)
  }

  private var bringsMarks: Bool {
    switch self {
    case .changed, .inItsPlace: true
    case .sameContents, .several: false
    }
  }

  /// Whether Return begins anew. The marks most likely belong to another document then.
  private var isFreshFirst: Bool { if case .inItsPlace = self { true } else { false } }

  /// Which work was chosen, or nil for none of it.
  func work(for answer: MarginMessage.Answer) -> EarlierWork? {
    switch answer {
    case .action: isFreshFirst ? nil : works.first
    case .otherAction: isFreshFirst ? works.first : nil
    case .choice(let index): works.indices.contains(index) ? works[index] : nil
    }
  }

  /// The time tells them apart, and the name of the file or the second where it doesn't.
  private func choices(_ now: Date) -> [String] {
    let words = Words.current.keeping
    let names = works.map(\.document.title)
    let haveNames = Set(names).count > 1
    func all(_ isExact: Bool) -> [String] {
      zip(works, names).map { work, name in
        let moment = words.moment(work.changedAt, now, isExact)
        return haveNames ? "\(name), \(moment)" : moment
      }
    }
    let short = all(false)
    return Set(short).count == short.count ? short : all(true)
  }
}
