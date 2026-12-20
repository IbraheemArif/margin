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

  /// What has to be looked at after marks were brought to another version of a PDF.
  public struct Check: Equatable, Sendable {
    /// Whether anything is blacked out at all.
    public var hasBlack: Bool
    /// Pages with something blacked out that may be others than they were, by their numbers in the window.
    public var black: [Int]
    /// The same for pages that are held back, by their numbers in the PDF.
    public var held: [Int]
    /// How many pages of both kinds aren't there any more.
    public var lostBlack: Int
    public var lostHeld: Int

    public init(hasBlack: Bool = false, black: [Int] = [], held: [Int] = [], lostBlack: Int = 0, lostHeld: Int = 0) {
      (self.hasBlack, self.black, self.held) = (hasBlack, black, held)
      (self.lostBlack, self.lostHeld) = (lostBlack, lostHeld)
    }
  }

  /// Everything said about work, details and signatures being saved on this Mac.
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
    /// Something was deleted, and something is still there.
    public var partlyForgotten: String
    public var forgettingGoesOn: String
    public var personUnread: String
    public var reasons: Reasons
    public var openInAnotherCopy: Saying
    public var forgotten: Saying
    public var keepAgain: String
    public var replaced: Saying
    public var tryAgain: String
    public var startAgain: String
    /// Something put another key in the place of this one while the app was running.
    public var putKeyBack: String
    public var putKeyBackMeans: String
    public var report: @Sendable (_ part: Part, _ damage: Damage, _ count: Int, _ isSetAside: Bool) -> Saying

    public var quitLoses: Saying
    public var quitUnsaved: String
    public var closeUnsaved: String
    /// A signature was written and not kept yet.
    public var quitWithInk: Saying
    public var closeWithInk: Saying
    /// A copy is still being written into a file.
    public var quitWhileWriting: Saying
    public var closeWhileWriting: Saying
    public var quit: String

    /// *today*, *on Tuesday*, and after a week the date. It goes on a sentence.
    public var day: @Sendable (_ date: Date, _ now: Date) -> String
    /// The day and the time, for choosing one of several, with the seconds if the minutes are the same.
    public var moment: @Sendable (_ date: Date, _ now: Date, _ isExact: Bool) -> String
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
    /// Another PDF was worked on that lay here under the same name.
    public var inItsPlace: String
    public var inItsPlaceMeans: String
    public var carryOn: String
    /// Opens a list to choose from.
    public var carryOnWith: String
    public var startFresh: String
    public var bringMarks: String
    public var brought: @Sendable (_ check: Check) -> Saying
    /// - Parameter hasAny: Whether anything else did have a place.
    public var broughtWithout: @Sendable (_ count: Int, _ hasAny: Bool, _ check: Check) -> Saying
    public var noMarks: Saying
    /// Added files can't be read any more. Some of them may have no name.
    public var broughtWithoutFiles: @Sendable (_ names: [String], _ count: Int) -> Saying
    /// Something was done before the question was answered.
    public var keptApart: Saying
    /// Nothing proves that this is the last state there was.
    public var mayBeOlder: Saying
  }

  /// Why something can't be opened or saved, and what can be done about it.
  public struct Reasons: Sendable {
    public var keyMissing: String
    public var keyDoesNotFit: String
    /// The same while the app has the right one.
    public var keyExchanged: String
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
    /// The same about details and signatures.
    public var personTooLarge: String
    public var closed: String
    public var unwritable: String
    public var tooSlow: String
  }

  /// What the store found something wrong with.
  public enum Part: CaseIterable, Sendable {
    case details, signatures, document, addedFile, list, key, everything, request
  }

  public enum Damage: CaseIterable, Sendable {
    case damaged, older, unexpected, missing, anotherKey, unreachable, newerVersion
    /// It was to be forgotten, and that is finished now.
    case asked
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
      inItsPlace: "This isn’t the PDF you worked on here.",
      inItsPlaceMeans: "It may be a new version of it, or another document with the same name.",
      carryOn: "Carry on",
      carryOnWith: "Carry on with…",
      startFresh: "Start fresh",
      bringMarks: "Bring my marks",
      brought: { check in
        Words.Saying(
          "Your marks are here.",
          "This PDF isn’t the one they were made on. " + look(check, at: "they are still in their place") + gone(check))
      },
      broughtWithout: { count, hasAny, check in
        let (what, it) = count == 1 ? ("One thing was", "it") : ("\(count) things were", "them")
        let lost = "\(what) on pages that aren’t in this PDF any more. Your earlier work still has \(it)."
        guard hasAny else { return Words.Saying("None of your marks had a place.", lost + gone(check)) }
        return Words.Saying(
          "Some of your marks had no place.", lost + " " + look(check, at: "the rest is in its place") + gone(check))
      },
      noMarks: Words.Saying("There were no marks to bring.", "Your pages are in the order you gave them."),
      broughtWithoutFiles: { names, count in
        let quoted = names.map { "“\($0)”" }
        let files =
          names.count == count && count < 4
          ? list(quoted)
          : count == 1 ? "A file you added" : "\(count) files you added"
        let (pages, it) = count == 1 ? ("Its pages", "it") : ("Their pages", "them")
        return Words.Saying(
          "\(files) can’t be brought back.",
          "\(pages) are missing here. Everything else is as you left it. Add \(it) again if you need \(it).")
      },
      keptApart: Words.Saying(
        "This is your earlier work.",
        "What you did just now is saved too. You can go back to it from the word beside the name."),
      mayBeOlder: Words.Saying(
        "This may be an older state of your work.",
        "The list that says which one was the last is gone. "
          + "Check that nothing is missing, above all what should be black.")),
    missing: {
      Words.Saying(
        "“\($0)” can’t be found.",
        "It was deleted, or it is on a disk that isn’t connected. Your work on it is still here.")
    },
    findIt: "Find it…",
    forgetWork: "Forget the work…",
    closed: "Your saved work can’t be opened.",
    closedMeans: "Until then, work is kept only until you quit.",
    unsaved: "Your last changes aren’t saved yet.",
    unsavedMeans: "The app keeps trying.",
    notRestored: "Your earlier work on this PDF can’t be shown.",
    notRestoredMeans: "It was left as it is, and what you do now is kept apart from it.",
    notForgotten: "It couldn’t be forgotten. Nothing was deleted.",
    partlyForgotten: "Not everything could be deleted.",
    forgettingGoesOn: "The rest goes when the app is next opened.",
    personUnread: "Your details and signatures can’t be read.",
    reasons: Words.Reasons(
      keyMissing: "Its key is gone from this Mac’s Keychain. "
        + "Start again to keep new work. The old work then stays locked, and can’t be opened here any more.",
      keyDoesNotFit: "The key in this Mac’s Keychain is another one. "
        + "Start again to keep new work. The old work then stays locked, and can’t be opened here any more.",
      keyExchanged: "Another key has taken the place of its own in this Mac’s Keychain.",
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
      personTooLarge: "There are too many signatures, or a detail is too long. Delete or shorten one in the settings.",
      closed: "It was closed a moment ago.",
      unwritable: "Something in it can’t be written down. Undo what you did last.",
      tooSlow: "The disk is taking very long."),
    openInAnotherCopy: Words.Saying(
      "This PDF is open in another copy of the app.",
      "Close it there to go on with that work. What you do here is kept apart from it."),
    forgotten: Words.Saying(
      "This document was forgotten.", "What you do in this window isn’t saved any more."),
    keepAgain: "Save it again",
    replaced: Words.Saying(
      "Something else deleted or replaced your saved work.",
      "What is open here is still saved, and so are your details and signatures. The rest can’t be brought back."),
    tryAgain: "Try again",
    startAgain: "Start again",
    putKeyBack: "Put it back",
    putKeyBackMeans: "Putting the right one back deletes the other.",
    report: { report($0, $1, count: $2, isSetAside: $3) },
    quitLoses: Words.Saying(
      "Quit and lose your work?",
      "It can’t be saved on this Mac right now, so it is kept only until you quit. "
        + "Send or save a copy first if you need it. Your PDFs stay as they are."),
    quitUnsaved: "Quit without your last changes?",
    closeUnsaved: "Close it without your last changes?",
    quitWithInk: Words.Saying(
      "Quit without keeping your signature?", "The name you wrote but didn’t keep is gone then."),
    closeWithInk: Words.Saying(
      "Close it without keeping your signature?", "The name you wrote but didn’t keep is gone then."),
    quitWhileWriting: Words.Saying(
      "Quit while a copy is still being saved?", "There may be no file then. Go back and wait a moment."),
    closeWhileWriting: Words.Saying(
      "Close it while a copy is still being saved?", "There may be no file then. Go back and wait a moment."),
    quit: "Quit",
    day: day,
    moment: { moment($0, $1, isExact: $2) },
    sent: { "Sent \($0)" },
    opened: { "Opened \($0)" })

  private static let locale = Locale(identifier: "en_CA")

  private static func daysAgo(_ date: Date, _ now: Date) -> Int {
    let calendar = Calendar.current
    let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now))
    return days.day ?? 0
  }

  private static func day(_ date: Date, _ now: Date) -> String {
    // A clock that was wrong can have left a date that is still to come.
    switch daysAgo(date, now) {
    case 0: "today"
    case 1: "yesterday"
    case 2..<7: "on " + date.formatted(.dateTime.weekday(.wide).locale(locale))
    default: "on " + date.formatted(.dateTime.day().month(.wide).locale(locale))
    }
  }

  private static func moment(_ date: Date, _ now: Date, isExact: Bool) -> String {
    let day =
      switch daysAgo(date, now) {
      case 0: "Today"
      case 1: "Yesterday"
      case 2..<7: date.formatted(.dateTime.weekday(.wide).locale(locale))
      case -300..<0, 7..<300: date.formatted(.dateTime.day().month(.wide).locale(locale))
      default: date.formatted(.dateTime.day().month(.wide).year().locale(locale))
      }
    let time: Date.FormatStyle = isExact ? .dateTime.hour().minute().second() : .dateTime.hour().minute()
    return day + " at " + date.formatted(time.locale(locale))
  }

  /// What to check, and above all which pages. Black on the wrong page leaves what it was meant for in the open.
  private static func look(_ check: Words.Check, at place: String) -> String {
    var sentence = "Check that \(place)"
    if !check.black.isEmpty {
      sentence += ", and above all what is black on \(pages(check.black))"
    } else if check.hasBlack {
      sentence += ", and above all what is black"
    }
    sentence += "."
    guard !check.held.isEmpty else { return sentence }
    let isOne = check.held.count == 1
    let held = pages(check.held)
    return sentence + " " + held.prefix(1).uppercased() + held.dropFirst()
      + (isOne
        ? " is held back, and may not be the one you meant." : " are held back, and may not be the ones you meant.")
  }

  /// What was to be hidden may be on another page now, for everybody to see.
  private static func gone(_ check: Words.Check) -> String {
    var sentence = ""
    if check.lostHeld > 0 {
      sentence +=
        check.lostHeld == 1
        ? " A page that was held back isn’t in this PDF any more."
        : " \(check.lostHeld) pages that were held back aren’t in this PDF any more."
    }
    if check.lostBlack > 0 {
      sentence +=
        check.lostBlack == 1
        ? " A page with something blacked out isn’t in this PDF any more."
        : " \(check.lostBlack) pages with something blacked out aren’t in this PDF any more."
    }
    return sentence.isEmpty ? "" : sentence + " Look whether what was on it stands on another page now."
  }

  private static func pages(_ numbers: [Int]) -> String {
    guard numbers.count > 1 else { return "page \(numbers.first ?? 1)" }
    guard numbers.count < 6 else { return "\(numbers.count) pages" }
    return "pages " + list(numbers.map(String.init))
  }

  private static func list(_ items: [String]) -> String {
    (items.count > 1 ? items.dropLast().joined(separator: ", ") + " and " : "") + (items.last ?? "")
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
      case .asked: "\(was) forgotten."
      }
    let next: String? =
      switch (part, damage) {
      case (.key, .missing): nil
      case (.request, _): "Nothing was deleted."
      case (_, .unreachable): "Nothing was changed. It is tried again when the app is next opened."
      case (_, .newerVersion): "Nothing was changed. Update the app to open \(isMany ? "them" : "it")."
      case (_, .asked): "That was begun before the app was last stopped, and is finished now."
      case (.list, _): "It was made again from the work itself, so older or forgotten work may be back."
      case (.details, _), (.signatures, _): "You can enter them again in the settings."
      case (.document, _): "The \(isMany ? "PDFs themselves are" : "PDF itself is") as before."
      default: nil
      }
    let aside = isSetAside ? "What is left of \(isMany ? "them" : "it") was set aside, not deleted." : nil
    let detail = [next, aside].compactMap { $0 }.joined(separator: " ")
    return Words.Saying("\(thing) \(happened)", detail.isEmpty ? nil : detail)
  }
}
