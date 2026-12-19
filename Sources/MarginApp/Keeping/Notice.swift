import Foundation
import MarginCore
import MarginUI
import PrivateStore

/// Something to say in a window, and what its buttons do.
struct Notice {
  var message: MarginMessage
  var onAnswer: @MainActor (MarginMessage.Answer) -> Void = { _ in }
  /// And not only about the file that was to be opened in this window.
  var isAboutEverything: Bool { !message.id.hasPrefix(Self.opening) }
  /// How the names of all messages begin that are about opening a file.
  static let opening = "opening"
  /// The name of the one that says that the store doesn't open.
  static let store = "store"

  init(
    _ saying: Words.Saying, _ kind: MarginMessage.Kind = .problem, id: String = UUID().uuidString,
    button: String? = nil, other: String? = nil,
    onAnswer: @escaping @MainActor (MarginMessage.Answer) -> Void = { _ in }
  ) {
    message = MarginMessage(
      id: id, kind: kind, title: saying.title, detail: saying.detail, action: button,
      otherAction: other)
    self.onAnswer = onAnswer
  }
}

private var words: Words.Keeping { Words.current.keeping }

extension Notice {
  init(_ message: MarginMessage) { self.message = message }

  /// The store doesn't open, and everything is kept in memory until it does.
  static func storeIsClosed(
    _ error: any Error, open: @escaping @MainActor (PrivateStore.LostKey) -> Void
  ) -> Notice {
    let problem = error as? StoreProblem
    let isLost = problem == .keyMissing || problem == .keyDoesNotFit
    let button =
      isLost ? words.startAgain : problem == .madeByNewerVersion ? nil : words.tryAgain
    return Notice(
      Words.Saying(words.closed, "\(reason(for: error)) \(words.closedMeans)"), id: store,
      button: button
    ) { _ in open(isLost ? .startAgain : .explain) }
  }

  /// - Parameter keepAgain: For a document that was forgotten while it was open.
  static func notKept(
    _ error: any Error, keepAgain: @escaping @MainActor () -> Void = {}
  ) -> Notice {
    let isForgotten = error as? StoreProblem == .forgotten
    return Notice(
      isForgotten
        ? words.forgotten
        : Words.Saying(words.unsaved, "\(reason(for: error)) \(words.unsavedMeans)"),
      id: "saving", button: isForgotten ? words.keepAgain : nil
    ) { _ in keepAgain() }
  }

  /// The document is open, without the work that was done on it before.
  static func notRestored(
    _ error: any Error, tryAgain: @escaping @MainActor () -> Void = {}
  ) -> Notice {
    if error as? StoreProblem == .openElsewhere {
      return Notice(words.openInAnotherCopy, button: words.tryAgain) { _ in tryAgain() }
    }
    return Notice(
      Words.Saying(words.notRestored, "\(reason(for: error)) \(words.notRestoredMeans)"),
      button: mayPass(error) ? words.tryAgain : nil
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
    Notice(Words.Saying(words.personUnread, reason(for: error)), id: "person")
  }

  static func personNotKept(_ error: any Error) -> Notice {
    Notice(Words.Saying(words.unsaved, "\(reason(for: error)) \(words.unsavedMeans)"), id: "person")
  }

  static func notForgotten(_ error: any Error) -> Notice {
    Notice(Words.Saying(words.notForgotten, reason(for: error)))
  }

  static var storeWasReplaced: Notice { Notice(words.replaced, id: "replaced") }

  static func report(_ report: Report, count: Int) -> Notice {
    // A key that was put back needs nothing from anyone.
    let kind: MarginMessage.Kind = report.what == .key && report.why == .missing ? .notice : .problem
    return Notice(
      words.report(.init(report.what), .init(report.why), count, report.isSetAside), kind)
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
    case .keyDoesNotFit: reasons.keyDoesNotFit
    case .keyRefused: reasons.keyRefused
    case .keychainFailed: reasons.keychainFailed
    // It was sealed with the right key, so it isn't damaged. Only another version can have made it.
    case .madeByNewerVersion, .notUnderstood: reasons.newerVersion
    case .readOnly: reasons.readOnly
    case .diskFull: reasons.diskFull
    case .busy, .openElsewhere: reasons.busy
    case .diskFailed, .storeReplaced, .closed, .forgotten: reasons.diskFailed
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
      }
  }
}

extension WorkQuestion {
  /// Says that there is earlier work and shows nothing of it. The dates tell several apart.
  func message(now: Date = .now) -> MarginMessage {
    let words = Words.current.keeping
    let questions = words.questions
    let title: String
    let detail: String
    switch self {
    case .changed: (title, detail) = (questions.changed, questions.changedMeans)
    case .sameContents(let documents):
      title =
        documents.count == 1
        ? questions.sameContents(words.day(documents[0].savedAt, now)) : questions.sameContentsOften
      detail = questions.freshLeaves
    case .several(let documents):
      title =
        documents.count == 1
        ? questions.before(words.day(documents[0].savedAt, now)) : questions.beforeOften
      detail = questions.freshLeaves
    }
    let choices = documents.count > 1 ? documents.map { words.moment($0.savedAt, now) } : []
    let action =
      if case .changed = self {
        questions.bringMarks
      } else {
        choices.isEmpty ? questions.carryOn : questions.carryOnWith
      }
    return MarginMessage(
      id: "question", kind: .question, title: title, detail: detail, action: action,
      choices: choices, otherAction: questions.startFresh)
  }

  var documents: [Document] {
    switch self {
    case .sameContents(let documents), .several(let documents): documents
    case .changed(let document): [document]
    }
  }

  /// What is left to ask once some of it was forgotten.
  func without(_ gone: DocumentID) -> WorkQuestion? {
    let left = documents.filter { $0.id != gone }
    guard !left.isEmpty else { return nil }
    return switch self {
    case .sameContents: .sameContents(left)
    case .several: .several(left)
    case .changed: self
    }
  }

  /// For work that was begun before the store could be asked.
  init?(_ match: Match) {
    switch match {
    case .none: return nil
    case .same(let document): self = .several([document])
    case .several(let documents): self = .several(documents)
    case .sameContents(let documents): self = .sameContents(documents)
    case .changed(let document): self = .changed(document)
    }
  }
}
