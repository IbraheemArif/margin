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
    /// How many marks and pages that are left out may not be where they were meant.
    public var places: Int
    /// Whether anything is blacked out, or left out, among them.
    public var hasBlack: Bool
    public var hasHeld: Bool
    /// The pages with something blacked out that may be others than they were, by their numbers in the window.
    public var black: [Int]
    /// The same for pages that are left out, by their numbers in the PDF. The wrong one would go out.
    public var held: [Int]
    /// How many pages that were left out, or had something blacked out, aren't there any more.
    public var lostHeld: Int
    public var lostBlack: Int

    public init(
      places: Int = 0, hasBlack: Bool = false, hasHeld: Bool = false, black: [Int] = [], held: [Int] = [],
      lostHeld: Int = 0, lostBlack: Int = 0
    ) {
      (self.places, self.hasBlack, self.hasHeld) = (places, hasBlack, hasHeld)
      (self.black, self.held, self.lostHeld, self.lostBlack) = (black, held, lostHeld, lostBlack)
    }
  }

  /// Everything said about work, details and signatures being saved on this Mac.
  public struct Keeping: Sendable {
    public var questions: Questions
    public var missing: @Sendable (_ name: String) -> Saying
    public var findIt: String
    public var forgetWork: String

    /// The store doesn't open. Over a document, with the reason after what that means.
    public var closed: String
    public var closedMeans: String
    /// The same in the empty window, where the work would be.
    public var stillHere: String
    public var stillHereMeans: String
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
    /// The key is gone, and with it the way to the old work. This asks whether to go on without that.
    public var putAside: String
    public var putAsideQuestion: Saying
    public var putAsideNow: String
    /// Something put another key in the place of this one while the app was running.
    public var putKeyBack: String
    public var putKeyBackMeans: String
    public var found: @Sendable (_ finding: Finding, _ isSetAside: Bool) -> Saying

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
    /// Goes to the first place to look at.
    public var showFirst: String
  }

  /// Why something can't be opened or saved, and what can be done about it.
  public struct Reasons: Sendable {
    public var keyMissing: String
    public var keyDoesNotFit: String
    /// The same while the app has the right one.
    public var keyExchanged: String
    public var keyRefused: String
    public var keychainFailed: String
    /// Three of them where *Try again* stands beside it, and saved work waits behind it.
    public var allowIt: String
    public var macDoesNotAnswer: String
    public var freeSpace: String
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

  /// What the store found, as far as somebody can do something about it. The exact cause goes into the log.
  public enum Finding: CaseIterable, Sendable {
    /// Work on some document is there no more, or can't be opened.
    case workLost
    /// Older work may be in the place of what was saved last, and forgotten work may be back.
    case older
    /// Details or signatures aren't as they were left.
    case person
    /// Something can't be read now, and can later.
    case unread
    /// The same, because a newer version saved it.
    case newer
    /// Everything was to be forgotten, and wasn't.
    case notForgotten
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
      carryOn: "Continue",
      carryOnWith: "Continue with…",
      startFresh: "Start fresh",
      bringMarks: "Continue",
      brought: { check in
        Words.Saying("Your earlier work is on this PDF now.", join("The PDF has changed.", look(check), gone(check)))
      },
      broughtWithout: { count, hasAny, check in
        let what = count == 1 ? "One thing" : "\(count) things"
        let lost = "\(what) had no page here. Your earlier work still has \(count == 1 ? "it" : "them")."
        guard hasAny else { return Words.Saying("None of your earlier work fits this PDF.", join(lost, gone(check))) }
        return Words.Saying(
          "Some of your earlier work is on this PDF now.", join(lost, look(check), gone(check)))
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
          + "Check that nothing is missing, above all what should be black."),
      showFirst: "Show the first"),
    missing: {
      Words.Saying(
        "“\($0)” can’t be found.",
        "It was deleted, or it is on a disk that isn’t connected. Your work on it is still here.")
    },
    findIt: "Find it…",
    forgetWork: "Forget the work…",
    closed: "Your earlier work can’t be opened right now.",
    closedMeans: "It’s still on this Mac.",
    stillHere: "Your work is still here.",
    stillHereMeans: "It’s locked, and the app couldn’t open it just now.",
    unsaved: "Your last changes aren’t saved yet.",
    unsavedMeans: "The app keeps trying.",
    notRestored: "Your earlier work on this PDF can’t be shown.",
    notRestoredMeans: "It was left as it is, and what you do now is kept apart from it.",
    notForgotten: "It couldn’t be forgotten. Nothing was deleted.",
    partlyForgotten: "Not everything could be deleted.",
    forgettingGoesOn: "The rest goes when the app is next opened.",
    personUnread: "Your details and signatures can’t be read.",
    reasons: Words.Reasons(
      keyMissing: "Its key is gone from this Mac’s Keychain. Until it’s back or you put this work aside, "
        + "new work is kept only until you quit.",
      keyDoesNotFit: "The key in this Mac’s Keychain is another one. Until the right one is back or you put this work "
        + "aside, new work is kept only until you quit.",
      keyExchanged: "Another key has taken the place of its own in this Mac’s Keychain.",
      keyRefused: "This Mac’s Keychain didn’t hand over its key.",
      keychainFailed: "This Mac’s Keychain isn’t working right now.",
      allowIt: "Press Try again, and choose Allow if macOS asks.",
      macDoesNotAnswer: "macOS isn’t answering. Try again, or restart your Mac.",
      freeSpace: "The disk is full. Free some space, then try again.",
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
    putAside: "Put it aside…",
    putAsideQuestion: Words.Saying(
      "Put your earlier work aside?",
      "It stays on this Mac, but without its key it can’t be opened here any more. New work is saved again."),
    putAsideNow: "Put It Aside",
    putKeyBack: "Put the key back",
    putKeyBackMeans: "Putting the right one back deletes the other.",
    found: { found($0, isSetAside: $1) },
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

  /// What to check. Black on the wrong page leaves what it was meant for in the open.
  private static func look(_ check: Words.Check) -> String { join(places(check), leftOut(check.held)) }

  private static func leftOut(_ pages: [Int]) -> String {
    guard let first = pages.first else { return "" }
    if pages.count == 1 { return "Page \(first) is left out, and may not be the one you meant." }
    let list = Words.list(pages)
    return list.prefix(1).uppercased() + list.dropFirst() + " are left out, and may not be the ones you meant."
  }

  private static func places(_ check: Words.Check) -> String {
    guard check.places > 0 else { return "" }
    let black = check.black.isEmpty ? "blacked out" : "blacked out on \(Words.list(check.black))"
    let above = [check.hasBlack ? black : nil, check.hasHeld && check.held.isEmpty ? "left out" : nil].compactMap { $0 }
    return "Check \(check.places == 1 ? "1 place" : "\(check.places) places") before you send it"
      + (above.isEmpty ? "." : ", above all what’s \(above.joined(separator: " or ")).")
  }

  /// What was to be hidden may be on another page now, for everybody to see. Whoever left a page out has to know that it
  /// was one of those, so each is called what it is called everywhere.
  private static func gone(_ check: Words.Check) -> String {
    func pages(_ count: Int, _ which: String) -> String? {
      count == 0 ? nil : "\(count) \(count == 1 ? "page" : "pages") \(which)"
    }
    let gone = [pages(check.lostHeld, "you left out"), pages(check.lostBlack, "with something blacked out")]
      .compactMap { $0 }
    guard !gone.isEmpty else { return "" }
    return gone.joined(separator: " and ")
      + (check.lostHeld + check.lostBlack == 1
        ? " is gone. What was on it may be on another page now."
        : " are gone. What was on them may be on other pages now.")
  }

  private static func join(_ sentences: String...) -> String {
    sentences.filter { !$0.isEmpty }.joined(separator: " ")
  }

  private static func list(_ items: [String]) -> String {
    (items.count > 1 ? items.dropLast().joined(separator: ", ") + " and " : "") + (items.last ?? "")
  }

  private static func found(_ finding: Words.Finding, isSetAside: Bool) -> Words.Saying {
    switch finding {
    case .workLost:
      Words.Saying(
        "Some of your saved work can’t be opened any more.",
        (isSetAside ? "What is left of it was set aside, not deleted. " : "") + "Your PDFs are as they were.")
    case .older:
      Words.Saying(
        "Some of your saved work may be older than you left it.",
        "Work you forgot may be back, too. Check before you send anything, above all what’s blacked out.")
    case .person:
      Words.Saying(
        "Your details or signatures aren’t as you left them.",
        "Look at them in the settings, and enter again what’s missing.")
    case .unread:
      Words.Saying(
        "Some of your saved work can’t be read right now.",
        "Nothing was changed. It’s tried again the next time you open the app.")
    case .newer:
      Words.Saying(
        "Some of your saved work is from a newer version of the app.", "Nothing was changed. Update the app to open it."
      )
    case .notForgotten:
      Words.Saying(
        "What you wanted to forget is still here.", "Nothing was deleted. Forget everything once more in the settings.")
    }
  }
}

extension Words.Keeping {
  /// The same document name and the same day twice tell nobody which is which, so the time is said too: *today at 2:05
  /// p.m.*
  public func dayAndTime(_ date: Date, _ now: Date) -> String {
    day(date, now) + " at " + date.formatted(.dateTime.hour().minute().locale(Self.locale))
  }

  /// How a document stands, and when it was opened last: *One thing left, opened today*.
  public func openedToo(_ status: String, _ day: String) -> String { "\(status), opened \(day)" }
}
