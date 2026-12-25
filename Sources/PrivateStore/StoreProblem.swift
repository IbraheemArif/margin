import Foundation

/// Everything that can go wrong, in words that can be shown as they are.
///
/// No case carries a name, a path or anything a person typed, so a problem is always safe to log.
public enum StoreProblem: Error, Equatable, Sendable {
  /// There are records, but the key that opens them is not in the Keychain any more.
  case keyMissing
  /// There is a key, but it is not the one the records were sealed with.
  case keyDoesNotFit
  /// The key is there, and macOS or the person did not let the app use it. Asking again can work.
  case keyRefused
  /// The Keychain itself failed, with the code macOS gave.
  case keychainFailed(Int32)

  case readOnly
  case diskFull
  /// Another copy of the app has held the store for too long.
  case busy
  /// A reading or writing error, with the code macOS gave.
  case diskFailed(Int32)

  /// What was asked for can't be read. It has been set aside where that was possible.
  case unreadable(Report)
  case madeByNewerVersion
  /// It opened, but it doesn't have the shape that was asked for. It is left as it is.
  case notUnderstood
  case cannotBeEncoded
  case tooLarge

  /// Someone has this document open already.
  case openElsewhere
  /// The file doesn't hold what it held when the work was saved.
  case contentsChanged
  case noSuchDocument
  case noSuchAttachment
  /// It was forgotten while it was open, so it isn't saved any more.
  case forgotten
  /// Forgetting was begun, and something stopped it before all of it was deleted. What was open of it isn't saved any
  /// more. Any other problem means that nothing was deleted.
  ///
  /// `goesOn` is true if it was written down, so that it is finished when the store is next opened.
  indirect case partlyForgotten(StoreProblem, goesOn: Bool)
  /// The whole store was removed or replaced while it was in use. It is thrown once. What is open stays
  /// open, and is saved to the store that is there from then on.
  case storeReplaced
  case closed

  /// Whether what was asked for is lost, and trying again can't bring it back.
  package var isGone: Bool {
    switch self {
    case .noSuchAttachment, .noSuchDocument, .unreadable: true
    default: false
    }
  }
}

/// Something in the store that couldn't be used.
public struct Report: Equatable, Hashable, Sendable {
  public enum What: String, Sendable, CaseIterable {
    case details, signatures, document, attachment
    /// The list of what is stored. It is made again from the records themselves.
    case index
    /// The key in the Keychain. It is put back if the app still has it in memory.
    case key
    /// Every record and the list.
    case everything
    /// The note that everything is to be forgotten.
    case request
  }

  public enum Why: String, Sendable, CaseIterable {
    /// Cut short, changed, or another record in its place.
    case damaged
    /// Real, but older than what was saved last.
    case older
    /// Real, but nothing says it should be there. For example, something forgotten that was put back.
    case unexpected
    /// It should be there and isn't.
    case missing
    /// Sealed with a key that isn't the current one.
    case anotherKey
    /// The disk or the permissions don't let the app read it. It is left where it is.
    case unreachable
    /// Saved by a version that this one doesn't know. It is left where it is.
    case newerVersion
    /// A note says that everything is to be forgotten, and the app was stopped before that was done. It is done now.
    /// This is only reported if the key is gone and so nothing proves that the note is from the app.
    case asked
  }

  public let what: What
  public let why: Why
  /// False if there was nothing to keep, or if the folder couldn't be written to.
  public let isSetAside: Bool

  public init(what: What, why: Why, isSetAside: Bool) {
    self.what = what
    self.why = why
    self.isSetAside = isSetAside
  }
}

extension StoreProblem {
  /// What stopped something in the store, which is either one of these already or what the disk said.
  init(any error: any Error) {
    self =
      switch error {
      case let problem as StoreProblem: problem
      case let error as DiskError: StoreProblem(error)
      default: .diskFailed(EIO)
      }
  }
}

extension StoreProblem: LocalizedError {
  public var errorDescription: String? {
    switch self {
    case .keyMissing:
      "The key to your saved work, details and signatures isn’t in this Mac’s Keychain any more, so they can’t be opened. Your PDFs are not affected."
    case .keyDoesNotFit:
      "The key in this Mac’s Keychain isn’t the one your saved work, details and signatures were locked with, so they can’t be opened. Your PDFs are not affected."
    case .keyRefused:
      "This Mac’s Keychain didn’t hand over the key to your saved work, details and signatures. Nothing was changed. You can try again."
    case .keychainFailed(let code):
      "This Mac’s Keychain isn’t working right now, so your saved work, details and signatures can’t be opened. Nothing was changed. (\(code))"
    case .readOnly:
      "Your work can’t be saved, because the folder it is kept in can’t be written to."
    case .diskFull:
      "Your work can’t be saved, because the disk is full."
    case .busy:
      "Another window is taking too long to save. Please try again."
    case .diskFailed(let code):
      "Your saved work couldn’t be read or written. (\(code))"
    case .unreadable(let report):
      report.description
    case .madeByNewerVersion:
      "This was saved by a newer version of the app. Nothing was changed. Please update the app to open it."
    case .notUnderstood:
      "Your saved work opened, but this version of the app doesn’t understand it. Nothing was changed."
    case .cannotBeEncoded:
      "This can’t be saved, because part of it has no value that can be stored."
    case .tooLarge:
      "This is too large to be kept."
    case .openElsewhere:
      "This document is already open in another window."
    case .contentsChanged:
      "This file has changed since your work on it was saved."
    case .noSuchDocument:
      "There is no saved work for this document."
    case .noSuchAttachment:
      "A file that was added to this document isn’t there any more."
    case .forgotten:
      "This document was forgotten while it was open, so changes to it aren’t kept."
    case .partlyForgotten(let why, let goesOn):
      "Not everything could be deleted. \(goesOn ? "It goes on when the app is next opened. " : "")\(why.localizedDescription)"
    case .storeReplaced:
      "Your saved work was removed or replaced while the app was using it."
    case .closed:
      "This document was closed, so changes to it aren’t kept."
    }
  }
}

extension Report: CustomStringConvertible {
  public var description: String {
    let thing =
      switch what {
      case .details: "The details you kept"
      case .signatures: "The signatures you kept"
      case .document: "The saved work for one document"
      case .attachment: "A file that was added to a document"
      case .index: "The list of what is saved"
      case .key: "The key to everything that is saved"
      case .everything: "Everything that was saved"
      case .request: "A request to forget everything"
      }
    let verb = what == .details || what == .signatures ? "were" : "was"
    let happened =
      switch why {
      case .missing where what == .key: "was deleted by something else and has been put back."
      case .unexpected where what == .request: "didn’t come from this app, so nothing was deleted."
      case .damaged: "\(verb) damaged and couldn’t be opened."
      case .older: "\(verb) replaced by an older version."
      case .unexpected: "turned up again after \(verb == "were" ? "they were" : "it was") removed."
      case .missing: "\(verb) deleted by something else."
      case .anotherKey: "\(verb) locked with another key and couldn’t be opened."
      case .unreachable: "couldn’t be read from the disk. Nothing was changed."
      case .newerVersion: "\(verb) saved by a newer version of the app. Nothing was changed."
      case .asked: "\(verb) deleted, because forgetting it had begun before the app was stopped."
      }
    let kept = isSetAside ? " What is left of it was set aside, not deleted." : ""
    return "\(thing) \(happened)\(kept)"
  }
}
