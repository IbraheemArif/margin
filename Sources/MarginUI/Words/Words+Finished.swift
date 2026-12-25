import Foundation

extension Words {
  /// Everything said about the folder that finished PDFs go to.
  public struct Finished: Sendable {
    /// What the folder is called unless somebody chooses another name.
    public var folder: String
    public var question: String
    public var explanation: String
    public var useFolder: String
    public var eachTime: String

    // In the Mac's own windows.
    public var createMessage: String
    public var folderLabel: String
    public var create: String
    /// There is a folder of that name already.
    public var confirmMessage: String
    public var chooseMessage: String
    public var confirm: String

    // In the last look.
    public var saveIn: @Sendable (_ folder: String) -> String
    public var saveAs: String

    // Afterwards.
    public var savedIn: @Sendable (_ folder: String) -> String
    /// The name was taken, so it has a number now.
    public var called: @Sendable (_ name: String) -> String
    public var show: String
    public var gone: @Sendable (_ folder: String) -> Saying
    public var closed: @Sendable (_ folder: String) -> Saying
    public var chooseNow: String
    public var notMade: String
    public var noPermission: String

    /// Under the buttons of the last look, while the person chooses where each copy goes.
    public var keepInOne: String

    // In the settings, and in the menu under *Saved*.
    public var title: String
    public var menu: String
    public var aboutFolder: String
    /// Under the name of the folder: where it is.
    public var place: @Sendable (_ parent: String) -> String
    public var noFolder: String
    public var notAsked: String
    public var chosenEachTime: String
    public var chooseAnother: String
    public var choose: String
    public var whenSaving: String
    public var intoFolder: String
    public var askEachTime: String
    /// Short, beside the two choices.
    public var intoFolderMeans: @Sendable (_ folder: String) -> String
    public var askMeans: String
    public var notAskedShort: String
    /// What *Forget everything* does with it.
    public var goes: String
    public var stays: @Sendable (_ folder: String) -> String
  }

  /// What opens under *Saved* in the title bar.
  public struct Standing: Sendable {
    /// What the button is about, for VoiceOver. Its value says how that stands.
    public var name: String
    public var help: String
    /// A day before today goes before the time.
    public var savedAt: @Sendable (_ date: Date, _ now: Date) -> String
    public var lastSavedAt: @Sendable (_ date: Date, _ now: Date) -> String
    public var isUnchanged: @Sendable (_ isPDF: Bool) -> String
    public var showOriginal: String
    public var showFolder: @Sendable (_ folder: String) -> String
    /// Opens a list of the others, each with its date.
    public var earlier: String
    public var noEarlier: String
    public var forget: String
    /// Everything is in memory, and nobody knows yet why.
    public var notOpenYet: String
  }
}

extension Words.Finished {
  static let english = Words.Finished(
    folder: "margin",
    question: "Where should finished PDFs go?",
    explanation: "One folder for all of them makes them easy to find. Only copies you finish go there.",
    useFolder: "Use Documents/margin",
    eachTime: "Choose each time",
    createMessage: "This app may then write into this one folder, and into nothing beside it.",
    folderLabel: "Folder:",
    create: "Create Folder",
    confirmMessage: "This folder is there already. Finished PDFs can go into it, and nothing in it is changed.",
    chooseMessage: "Finished PDFs go into the folder you choose.",
    confirm: "Use This Folder",
    saveIn: { "Save in \($0)" },
    saveAs: "Save as…",
    savedIn: { "Saved in the folder \($0)" + ($0.hasSuffix(".") ? "" : ".") },
    called: { "It is called “\($0)”." },
    show: "Show in Finder",
    gone: {
      Words.Saying(
        "“\($0)” can’t be found.", "The folder was deleted or moved to the Trash, or its disk isn’t connected.")
    },
    closed: { Words.Saying("“\($0)” can’t be written to.", "macOS doesn’t let this app write into the folder.") },
    chooseNow: "Choose where this copy goes.",
    notMade: "That folder can’t be used.",
    noPermission: "macOS gave no lasting permission for it.",
    keepInOne: "Keep finished PDFs in one folder…",
    title: "Finished PDFs",
    menu: "Finished PDFs Folder…",
    aboutFolder:
      "Copies you finish can go into one folder, where they are easy to find. Nothing else is written there.",
    place: { "In \($0)" },
    noFolder: "No folder yet",
    notAsked: "You’re asked the first time you save a copy.",
    chosenEachTime: "You choose where each one goes.",
    chooseAnother: "Choose another folder…",
    choose: "Choose a folder…",
    whenSaving: "When I save a copy",
    intoFolder: "Save into this folder",
    askEachTime: "Ask me each time",
    intoFolderMeans: { "Straight into \($0)" },
    askMeans: "You choose each time",
    notAskedShort: "Asked the first time",
    goes: "Which folder your finished PDFs go to",
    stays: { "The folder “\($0)” stays too, with everything in it." })
}

extension Words.Standing {
  static let english = Words.Standing(
    name: "Your work",
    help: "How your work is saved",
    savedAt: { "Saved \(moment($0, $1))" },
    lastSavedAt: { "Last saved \(moment($0, $1))" },
    isUnchanged: { $0 ? "Your original PDF is unchanged" : "Your original file is unchanged" },
    showOriginal: "Show Original in Finder",
    showFolder: { "Show \($0) Folder in Finder" },
    earlier: "Go Back to Earlier Work",
    noEarlier: "No Earlier Work",
    forget: "Forget This Document…",
    notOpenYet: "Your saved work isn’t open yet.")

  /// The time is written the way the person has it on their Mac.
  private static func moment(_ date: Date, _ now: Date) -> String {
    let time = "at " + date.formatted(date: .omitted, time: .shortened)
    guard !Calendar.current.isDate(date, inSameDayAs: now) else { return time }
    return Words.Keeping.english.day(date, now) + " " + time
  }
}
