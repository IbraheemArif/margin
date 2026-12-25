import Foundation
import MarginCore
import MarginUI
import PrivateStore

/// Something to say in a window, and what its buttons do.
struct Notice {
  var message: MarginMessage
  var onAnswer: @MainActor (MarginMessage.Answer) -> Void = { _ in }
  var onClose: @MainActor () -> Void = {}
  /// A copy or saved work isn't what somebody takes it for. That comes before anything else, and is never left out.
  var isDanger = false
  /// It is about the document in the window, and goes with it.
  var isOfDocument = false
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
  static func storeIsClosed(
    _ error: any Error, open: @escaping @MainActor (PrivateStore.LostKey) -> Void
  ) -> Notice {
    let problem = error as? StoreProblem
    let isLost = problem == .keyMissing || problem == .keyDoesNotFit
    let button =
      isLost ? words.startAgain : problem == .madeByNewerVersion ? nil : words.tryAgain
    let reason = problem == .keyDoesNotFit ? words.reasons.keyDoesNotFit : reason(for: error)
    return Notice(
      Words.Saying(words.closed, "\(reason) \(words.closedMeans)"), id: store, button: button, isDanger: true
    ) { _ in
      open(isLost ? .startAgain : .explain)
    }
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
    if restored.mayBeOlder { sayings.append(questions.mayBeOlder) }
    if let fitted = restored.fitted {
      let black = packet.pages.enumerated().filter { _, page in
        page.hasBlackout || page.cutOff.contains(where: \.isBlackout)
      }
      let check = Words.Check(
        hasBlack: !black.isEmpty,
        black: black.filter { fitted.doubtfulBlack.contains($0.element.id) }.map { $0.offset + 1 },
        held: fitted.doubtfulHeld.map { $0 + 1 }, lostBlack: fitted.lostBlack, lostHeld: fitted.lostHeld)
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
    return Notice(first, isDanger: true)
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

  static func report(_ report: Report, count: Int) -> Notice {
    // A key that was put back needs nothing from anyone, nor does what was to be forgotten and is gone.
    let isDone = report.what == .key && report.why == .missing || report.why == .asked
    let kind: MarginMessage.Kind = isDone ? .notice : .problem
    return Notice(
      words.report(.init(report.what), .init(report.why), count, report.isSetAside), kind, isDanger: !isDone)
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

extension Words.Part {
  fileprivate init(_ what: Report.What) {
    self =
      switch what {
      case .details: .details
      case .signatures: .signatures
      case .document: .document
      case .attachment: .addedFile
      case .index: .list
      case .key: .key
      case .everything: .everything
      case .request: .request
      }
  }
}

extension Words.Damage {
  fileprivate init(_ why: Report.Why) {
    self =
      switch why {
      case .damaged: .damaged
      case .older: .older
      case .unexpected: .unexpected
      case .missing: .missing
      case .anotherKey: .anotherKey
      case .unreachable: .unreachable
      case .newerVersion: .newerVersion
      case .asked: .asked
      }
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
