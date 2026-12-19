import Foundation

extension Words {
  /// What happened, and what that means or what to do about it.
  public struct Saying: Equatable, Sendable {
    public var title: String
    public var detail: String?

    public init(_ title: String, _ detail: String? = nil) {
      self.title = title
      self.detail = detail
    }
  }

  /// Everything said about work, details and signatures being kept on this Mac.
  public struct Keeping: Sendable {
    public var questions: Questions
    public var missing: @Sendable (_ name: String) -> Saying
    public var findIt: String
    public var forgetWork: String

    /// The store doesn't open.
    public var closed: String
    public var closedMeans: String
    /// The store is open, and something can't be saved.
    public var unsaved: String
    public var unsavedMeans: String
    /// Earlier work on a PDF can't be shown.
    public var notRestored: String
    public var notRestoredMeans: String
    public var notForgotten: String
    public var personUnread: String
    public var reasons: Reasons
    public var openInAnotherCopy: Saying
    public var forgotten: Saying
    public var keepAgain: String
    public var replaced: Saying
    public var tryAgain: String
    public var startAgain: String
    public var report: @Sendable (_ part: Part, _ damage: Damage, _ count: Int, _ isSetAside: Bool) -> Saying

    public var quitLoses: Saying
    public var quitUnsaved: String
    public var closeUnsaved: String
    /// A name is on the signature pad, and nobody has said yet whether to keep it.
    public var quitWithThePad: Saying
    public var closeThePad: Saying
    public var quit: String

    /// *today*, *on Tuesday*, and after a week the date. It goes on a sentence.
    public var day: @Sendable (_ date: Date, _ now: Date) -> String
    /// The day and the time, for choosing one of several.
    public var moment: @Sendable (_ date: Date, _ now: Date) -> String
    public var sent: @Sendable (_ day: String) -> String
    public var opened: @Sendable (_ day: String) -> String
  }

  public struct Questions: Sendable {
    /// A PDF that holds the same was worked on. It may be this one, or the same form for someone else.
    public var sameContents: @Sendable (_ day: String) -> String
    public var sameContentsOften: String
    public var before: @Sendable (_ day: String) -> String
    public var beforeOften: String
    public var freshLeaves: String
    public var changed: String
    public var changedMeans: String
    public var carryOn: String
    /// Opens a list to choose from.
    public var carryOnWith: String
    public var startFresh: String
    public var bringMarks: String
    public var brought: @Sendable (_ hasBlack: Bool) -> Saying
    public var broughtWithout: @Sendable (_ count: Int) -> Saying
    /// Something was done before the question was answered.
    public var keptApart: Saying
  }

  /// Why something can't be opened or saved, and what can be done about it.
  public struct Reasons: Sendable {
    public var keyMissing: String
    public var keyDoesNotFit: String
    public var keyRefused: String
    public var keychainFailed: String
    public var newerVersion: String
    public var readOnly: String
    public var diskFull: String
    public var busy: String
    public var diskFailed: String
    public var damaged: String
    public var addedFileMissing: String
    public var tooLarge: String
    public var unwritable: String
    public var tooSlow: String
  }

  /// What the store found something wrong with.
  public enum Part: CaseIterable, Sendable {
    case details, signatures, document, addedFile, list, key, everything, request
  }

  public enum Damage: CaseIterable, Sendable {
    case damaged, older, unexpected, missing, anotherKey, unreachable, newerVersion
  }
}

extension Words.Keeping {
  static let english = Words.Keeping(
    questions: Words.Questions(
      sameContents: { "You worked on a PDF just like this one \($0)." },
      sameContentsOften: "You worked on PDFs just like this one before.",
      before: { "You worked on this PDF \($0)." },
      beforeOften: "You worked on this PDF more than once.",
      freshLeaves: "Starting fresh leaves that work as it is.",
      changed: "This PDF has changed since you worked on it.",
      changedMeans: "Your marks may no longer be in the right place.",
      carryOn: "Carry on",
      carryOnWith: "Carry on with…",
      startFresh: "Start fresh",
      bringMarks: "Bring my marks",
      brought: { hasBlack in
        Words.Saying(
          "Your marks are here.",
          "This PDF has changed. Check that they are still in their place\(hasBlack ? ", and above all what is black" : "")."
        )
      },
      broughtWithout: { count in
        Words.Saying(
          "Some of your marks had no place.",
          "\(count == 1 ? "One thing was" : "\(count) things were") on pages that aren’t in this PDF any more. "
            + "Your earlier work still has \(count == 1 ? "it" : "them"). Check that the rest is in its place.")
      },
      keptApart: Words.Saying(
        "This is your earlier work.",
        "What you did just now is kept too, and offered the next time you open this PDF.")),
    missing: {
      Words.Saying(
        "“\($0)” can’t be found.",
        "It was deleted, or it is on a disk that isn’t connected. Your work on it is still here.")
    },
    findIt: "Find it…",
    forgetWork: "Forget the work…",
    closed: "Your saved work can’t be opened.",
    closedMeans: "Until then, work is kept only until you quit.",
    unsaved: "Your last changes aren’t kept yet.",
    unsavedMeans: "The app keeps trying.",
    notRestored: "Your earlier work on this PDF can’t be shown.",
    notRestoredMeans: "It was left as it is, and what you do now is kept apart from it.",
    notForgotten: "It couldn’t be forgotten. Nothing was deleted.",
    personUnread: "Your details and signatures can’t be read.",
    reasons: Words.Reasons(
      keyMissing: "Its key is gone from this Mac’s Keychain. "
        + "Start again to keep new work. The old work is set aside, not deleted.",
      keyDoesNotFit: "The key in this Mac’s Keychain is another one. "
        + "Start again to keep new work. The old work is set aside, not deleted.",
      keyRefused: "This Mac’s Keychain didn’t hand over its key.",
      keychainFailed: "This Mac’s Keychain isn’t working right now.",
      newerVersion: "It was saved by a newer version of the app. Update the app to open it.",
      readOnly: "The folder it is kept in can’t be written to.",
      diskFull: "The disk is full. Make some room on it.",
      busy: "Another copy of the app is using it.",
      diskFailed: "The disk doesn’t answer as it should.",
      damaged: "It is damaged.",
      addedFileMissing: "A file that was added to it isn’t there any more.",
      tooLarge: "There is too much of it. Undo something, or send a copy.",
      unwritable: "Something in it can’t be written down. Undo what you did last.",
      tooSlow: "The disk is taking very long."),
    openInAnotherCopy: Words.Saying(
      "This PDF is open in another copy of the app.",
      "Close it there to go on with that work. What you do here is kept apart from it."),
    forgotten: Words.Saying(
      "This document was forgotten.", "What you do in this window isn’t kept any more."),
    keepAgain: "Keep it again",
    replaced: Words.Saying(
      "Something else deleted or replaced your saved work.",
      "What is open here is still kept, and so are your details and signatures. The rest can’t be brought back."),
    tryAgain: "Try again",
    startAgain: "Start again",
    report: { report($0, $1, count: $2, isSetAside: $3) },
    quitLoses: Words.Saying(
      "Quit and lose your work?",
      "It can’t be saved on this Mac right now, so it is kept only until you quit. "
        + "Send or save a copy first if you need it. Your PDFs stay as they are."),
    quitUnsaved: "Quit without your last changes?",
    closeUnsaved: "Close it without your last changes?",
    quitWithThePad: Words.Saying(
      "Quit without your new signature?", "You wrote it, and it isn’t kept yet."),
    closeThePad: Words.Saying(
      "Close it without your new signature?", "You wrote it, and it isn’t kept yet."),
    quit: "Quit",
    day: day,
    moment: moment,
    sent: { "Sent \($0)" },
    opened: { "Opened \($0)" })

  private static let locale = Locale(identifier: "en_CA")

  private static func daysAgo(_ date: Date, _ now: Date) -> Int {
    let calendar = Calendar.current
    let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now))
    return days.day ?? 0
  }

  private static func day(_ date: Date, _ now: Date) -> String {
    switch daysAgo(date, now) {
    case ...0: "today"
    case 1: "yesterday"
    case 2..<7: "on " + date.formatted(.dateTime.weekday(.wide).locale(locale))
    default: "on " + date.formatted(.dateTime.day().month(.wide).locale(locale))
    }
  }

  private static func moment(_ date: Date, _ now: Date) -> String {
    let day =
      switch daysAgo(date, now) {
      case ...0: "Today"
      case 1: "Yesterday"
      case 2..<7: date.formatted(.dateTime.weekday(.wide).locale(locale))
      case 7..<300: date.formatted(.dateTime.day().month(.wide).locale(locale))
      default: date.formatted(.dateTime.day().month(.wide).year().locale(locale))
      }
    return day + " at " + date.formatted(.dateTime.hour().minute().locale(locale))
  }

  private static func report(
    _ part: Words.Part, _ damage: Words.Damage, count: Int, isSetAside: Bool
  ) -> Words.Saying {
    let isMany = part == .details || part == .signatures || count > 1
    let (was, it) = isMany ? ("were", "they") : ("was", "it")
    let thing =
      switch part {
      case .details: "Your saved details"
      case .signatures: "Your saved signatures"
      case .document: count == 1 ? "The work on one document" : "\(count) documents you worked on"
      case .addedFile: count == 1 ? "A file you added to a document" : "\(count) files you added to documents"
      case .list: "The list of your saved work"
      case .key: "The key to your saved work"
      case .everything: "All of your saved work"
      case .request: "A request to forget everything"
      }
    let happened =
      switch damage {
      case .missing where part == .key: "was deleted by something else and has been put back."
      case .unexpected where part == .request: "didn’t come from this app."
      case .damaged: "\(was) damaged and can’t be opened."
      case .older: "\(was) exchanged for an older version."
      case .unexpected: "turned up again after \(it) \(was) removed."
      case .missing: "\(was) deleted by something else."
      case .anotherKey: "\(was) locked with another key and can’t be opened."
      case .unreachable: "can’t be read from the disk."
      case .newerVersion: "\(was) saved by a newer version of the app."
      }
    let next: String? =
      switch (part, damage) {
      case (.key, .missing): nil
      case (.request, _): "Nothing was deleted."
      case (_, .unreachable): "Nothing was changed. It is tried again when the app is next opened."
      case (_, .newerVersion): "Nothing was changed. Update the app to open \(isMany ? "them" : "it")."
      case (.list, _): "It was made again from the work itself."
      case (.details, _), (.signatures, _): "You can enter them again in the settings."
      case (.document, _): "The \(isMany ? "PDFs themselves are" : "PDF itself is") as before."
      default: nil
      }
    let aside = isSetAside ? "What is left of \(isMany ? "them" : "it") was set aside, not deleted." : nil
    let detail = [next, aside].compactMap { $0 }.joined(separator: " ")
    return Words.Saying("\(thing) \(happened)", detail.isEmpty ? nil : detail)
  }
}
