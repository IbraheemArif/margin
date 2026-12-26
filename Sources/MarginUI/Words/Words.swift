import Foundation

/// Every word the interface says.
///
/// Each language is one file that fills this in, so nothing can be left out and whole sentences can be written the way
/// that language counts. To add one, copy `Words+English.swift`, translate it and add it to `all`.
public struct Words: Sendable {
  public var bar: Bar
  public var tools: Tools
  public var pages: Pages
  public var margin: Margin
  public var elsewhere: Elsewhere
  public var look: Look
  public var saving: Saving
  public var finished: Finished
  public var standing: Standing
  public var again: Again
  public var reverting: Reverting
  public var card: Card
  public var hiding: Hiding
  public var labels: Labels
  public var splitting: Splitting
  public var picking: Picking
  public var comparing: Comparing
  public var signature: Signature
  public var password: Password
  public var empty: Empty
  public var practice: Practice
  public var details: Details
  public var settings: Settings
  public var selecting: Selecting
  public var typing: Typing
  public var links: Links
  public var shelf: Shelf
  public var remarks: Remarks
  public var index: Index
  public var blanks: Blanks
  public var goToPage: GoToPage
  public var menus: Menus
  public var help: Help
  public var about: About
  public var keeping: Keeping
  public var general: General

  /// By language code.
  static let all: [String: Words] = ["en": .english]

  /// The first language the person reads that there are words for.
  public static let current: Words = {
    for language in Locale.preferredLanguages {
      let code = Locale(identifier: language).language.languageCode?.identifier ?? ""
      if let words = all[code] { return words }
    }
    return .english
  }()

  /// Names in the menu bar and in the menu under the pointer, in title case as everywhere on a Mac. Everything in the
  /// window is in sentence case, so what stands in both places is here and there.
  public struct Menus: Sendable {
    public var copy: String
    public var lookUp: @Sendable (_ words: String) -> String
    public var highlight: String
    /// For the one under the pointer, while the words it lies on are selected.
    public var deleteHighlight: String
    /// For a text that the person typed. What is printed has `Remarks.editWords`.
    public var edit: String
    public var duplicate: String
    public var delete: String
    /// Says that nothing belongs in the one under the pointer.
    public var notABlank: String
    public var signature: String
    /// With the number of pages that are chosen, if it is more than one.
    public var turnRight: @Sendable (_ count: Int) -> String
    public var turnLeft: @Sendable (_ count: Int) -> String
    public var moveUp: @Sendable (_ count: Int) -> String
    public var moveDown: @Sendable (_ count: Int) -> String
    public var leaveOut: @Sendable (_ count: Int) -> String
    /// For good, and not to where the pages lie that are left out.
    public var deletePages: @Sendable (_ count: Int) -> String
    public var addBlankPage: String
    public var insertPages: String
    public var putBack: String
    public var print: String
    public var savePages: @Sendable (_ count: Int) -> String
    public var goToPage: String
    /// Shows a page again as it lay before it was straightened.
    public var removeStraightening: String
    /// Puts the keyboard in the pages at the left.
    public var choosePages: String
    public var helpMenu: String
    public var help: @Sendable (_ app: String) -> String
    /// Opens the form that the app draws itself.
    public var practice: String
    public var report: String
    /// In private, unlike the other one.
    public var reportSecurity: String
    public var newer: String
    /// Enlarges what is under the pointer.
    public var lens: String
    /// Several files become one document.
    public var join: String
    public var joinButton: String
    public var findPrivate: String
    public var pickPages: String
    public var pageNumbers: String
    public var watermark: String
    public var addBookmark: String
    public var removeBookmark: String
    public var showPages: String
    public var hidePages: String
    public var showMargin: String
    public var hideMargin: String
    /// The column of saved things.
    public var showYours: String
    public var hideYours: String
    /// Lists of their own in the menu of tools.
    public var shape: String
    public var stampWith: String
  }

  public struct GoToPage: Sendable {
    public var title: String
    public var explanation: @Sendable (_ count: Int) -> String
    public var field: String
    public var go: String
  }

  public struct Help: Sendable {
    public struct Part: Sendable {
      public var name: String
      public var text: String
    }

    public struct Page: Sendable {
      /// In the column at the left.
      public var name: String
      public var title: String
      public var explanation: String
      public var parts: [Part] = []
    }

    public var help: String
    public var tools: Page
    public var about: @Sendable (_ tool: ToolbarTool) -> String
    /// The button among the tools that is none.
    public var aboutYours: String
    /// And of those at the end.
    public var aboutPicking: String
    public var aboutNumbers: String
    public var aboutWatermark: String
    public var pages: Page
    public var margin: Page
    public var sending: Page
    public var keys: Page
    /// What no menu says: with the tools, after the letters that pick them up, and everywhere else.
    public var toolKeys: [HelpKey]
    public var otherKeys: [HelpKeyGroup]
    /// A key in words, for VoiceOver: *Shift Command S*.
    public var spoken: @Sendable (_ key: String) -> String
    /// The field over the keys, and what is said if no name has these letters.
    public var findKey: String
    public var noKey: @Sendable (_ letters: String) -> String
    /// While something lies under what is seen.
    public var more: String
    public var practice: String
    public var report: String
    public var reportExplanation: String
  }

  public struct About: Sendable {
    public var title: @Sendable (_ app: String) -> String
    /// - Parameter day: When it was released. Nil for one that wasn't.
    public var version: @Sendable (_ number: String, _ day: String?) -> String
    public var sentence: String
    public var licence: String
    public var font: String
    public var source: String
    public var readFont: String
    public var newer: String
  }

  public struct Selecting: Sendable {
    public var noWords: String
    public var noWordsDetail: String
    /// Said by VoiceOver.
    public var allWords: String
    /// Find has no words to look through on some pages, or on all of them.
    public var unread: @Sendable (_ pages: [Int], _ isAll: Bool) -> String
    public var unreadDetail: @Sendable (_ count: Int) -> String
    /// Nothing was found, and these pages were only read from their pictures.
    public var areScans: @Sendable (_ pages: [Int], _ isAll: Bool) -> String
    public var areScansDetail: String
  }

  /// What the document holds, in the place of the notes.
  public struct Index: Sendable {
    public var contents: String
    public var marks: String
    public var found: String
    public var close: String
    public var noContents: String
    public var noMarks: String
    public var addBookmark: String
    public var removeBookmark: String
    /// The same, where it is said beside a list of others.
    public var removeBookmarkFrom: @Sendable (_ page: Int) -> String
    /// Over what somebody else wrote. The date isn't always known.
    public var comment: @Sendable (_ author: String, _ date: Date?) -> String
    public var copyAll: String
    public var copied: String
    public var open: String
  }

  /// What someone writes in the margin.
  public struct Remarks: Sendable {
    /// Changes the printed words themselves.
    public var edit: String
    /// The same where the text is larger than there is room for.
    public var editInShort: String
    /// The same in the menus.
    public var editWords: String
    public var highlight: String
    public var note: String
    public var hint: String
    public var write: String
    public var delete: String
    public var done: String
    public var menu: String
    /// Of somebody whose name the file doesn't say.
    public var comment: String
    public var staysHere: String
    /// Why a line of print can't be changed.
    public var isCovered: Saying
    public var isUpright: Saying
    /// Stand in a quote for words that are covered.
    public var blackedOut: String
    public var whitedOut: String
  }

  /// Everything that was saved, at the foot of the margin.
  public struct Shelf: Sendable {
    public var title: String
    public var edit: String
    public var add: String
    public var empty: String
    public var today: String
    public var help: @Sendable (_ name: String) -> String
    public var stamps: String
    public var stampWords: [String]
    public var whereToPut: String
    /// Under the title, in one or two lines.
    public var hint: String
    public var close: String
    public var signature: String
    public var addSignature: String
    /// On the button that opens all of it.
    public var switchHelp: String
  }

  public struct Links: Sendable {
    public var openQuestion: @Sendable (_ host: String) -> String
    public var mailQuestion: @Sendable (_ person: String) -> String
    public var open: String
    public var nowOn: @Sendable (_ page: Int) -> String
    public var back: @Sendable (_ page: Int) -> String
  }

  /// What a blank is called if nothing printed beside it says so.
  public struct Blanks: Sendable {
    public var line: String
    public var box: String
    public var signature: String
  }

  public struct Typing: Sendable {
    public var noRoomInBlank: String
    public var noRoomOnPage: String
  }

  /// The same as what was just blacked out stands somewhere else too.
  public struct Elsewhere: Sendable {
    /// - Parameter texts: The longest first. There is always one.
    public var onPage: @Sendable (_ texts: [String], _ number: Int) -> String
    public var inPlaces: @Sendable (_ texts: [String], _ count: Int) -> String
    /// - Parameter count: Of the texts, not of the places.
    public var wouldStay: @Sendable (_ count: Int) -> String
    public var blackOutThere: String
    public var blackOutAll: String
  }

  public struct General: Sendable {
    public var cancel: String
    public var close: String
    public var done: String
    /// A name with the letter that chooses it.
    public var withKey: @Sendable (_ name: String, _ key: String) -> String
    /// Of a switch, for VoiceOver.
    public var on: String
    public var off: String
    public var message: String
    public var problem: String
    public var question: String
  }

  public struct Bar: Sendable {
    public var saved: String
    /// The last changes aren't safe yet, and that takes a while.
    public var saving: String
    /// They couldn't be saved, and are tried again.
    public var notSaved: String
    /// It is only in memory, and gone when the app quits.
    public var notOnThisMac: String
    public var send: String
    public var find: String
    public var findInDocument: String
    public var next: String
    public var previous: String
    public var closeFind: String
    public var count: @Sendable (_ current: Int, _ total: Int) -> String
    /// While there are still pages to read.
    public var countSoFar: @Sendable (_ current: Int, _ total: Int) -> String
    /// When the search stopped at its most.
    public var countMore: @Sendable (_ current: Int, _ total: Int) -> String
    public var nothingFound: String
    public var looking: String
    /// Of the button that says which page is in view.
    public var page: String
    public var goToPage: String
    public var previousPage: String
    public var nextPage: String
    public var zoom: String
    public var zoomHelp: String
    public var fitWidth: String
    public var fitPage: String
    public var actualSize: String
    public var typeNumber: String
    public var smaller: String
    public var larger: String
    public var undo: String
    public var redo: String
    public var pages: String
    public var margin: String
    /// What a press on one of these two does.
    public var sideHelp: @Sendable (_ name: String, _ isOpen: Bool) -> String
    public var view: String
    public var viewHelp: String
    public var print: String
    /// Takes the last look, and then asks where to.
    public var save: String
    public var saveHelp: String
    /// In the menu under how the work stands, if it can't be kept.
    public var tryAgain: String
  }

  public struct Tools: Sendable {
    public var tools: String
    /// Opens the list of those that there is no room for.
    public var further: String
    /// The same under its sign.
    public var more: String
    /// Under their signs, so they are short.
    public var names: @Sendable (_ tool: ToolbarTool) -> String
    /// What to do with the one in hand.
    public var hints: @Sendable (_ tool: ToolbarTool) -> String
    /// What can be done with what is there now, which goes before the tool.
    public var moments: @Sendable (_ moment: ToolMoment) -> String
    /// The same for Sign where several people sign, and nobody knows yet which of them this is.
    public var whoseLine: String
    public var pen: String
    public var highlighter: String
    public var arrow: String
    public var box: String
    public var circle: String
    public var line: String
    public var star: String
    public var hexagon: String
    public var bubble: String
    /// Dashes, and what a shape is filled with.
    public var lineStyle: String
    public var whole: String
    public var dashed: String
    public var fills: @Sendable (TextOptions.Ground) -> String
    public var shape: String
    public var width: String
    public var thin: String
    public var medium: String
    public var thick: String
    public var colour: String
    public var rust: String
    public var blue: String
    public var black: String
    /// What answers are written with.
    public var darkBlue: String
    public var yellow: String
    public var size: String
    public var smaller: String
    public var larger: String
    public var points: @Sendable (_ size: Int) -> String
    public var wordsOnly: String
    public var wordsHelp: String
    public var area: String
    public var areaHelp: String
    public var options: @Sendable (_ tool: String) -> String
    /// Typed words look like the print beside them.
    public var matchPage: String
    public var matchHelp: String
    public var matchForm: String
    public var matchFormHelp: String
    public var font: String
    /// The one the Mac itself writes with.
    public var ownFont: String
    public var moreFonts: String
    public var style: String
    public var bold: String
    public var italic: String
    public var alignment: String
    public var alignments: @Sendable (TextOptions.Alignment) -> String
    public var ground: String
    public var grounds: @Sendable (TextOptions.Ground) -> String
  }

  public struct Pages: Sendable {
    public var pages: String
    public var page: @Sendable (_ number: Int) -> String
    public var current: String
    public var chosen: String
    public var choose: String
    public var drawing: String
    public var moveUp: String
    public var moveDown: String
    public var carried: @Sendable (_ count: Int) -> String
    /// Said while they are read, if that takes a moment.
    public var adding: @Sendable (_ files: [String]) -> String
    /// Files that can't be put among the pages.
    public var notAdded: @Sendable (_ files: [String]) -> String
    /// Why, if it isn't the same for all of them.
    public var notAddedBecause: @Sendable (_ files: [String], _ why: String) -> String
    public var lockedDetail: String
    public var add: String
    /// What the plus under the last page adds.
    public var addHelp: String
    public var blank: String
    public var fromFile: String
    public var straighten: String
    /// Beside a scan that leans.
    public var isCrooked: String
    /// The same where the text is larger than there is room for.
    public var isCrookedInShort: String
    public var straightening: @Sendable (_ number: Int, _ count: Int) -> String
    /// The same while nobody knows yet which of all pages are crooked.
    public var lookingForCrooked: @Sendable (_ number: Int, _ count: Int) -> String
    public var straightened: @Sendable (_ count: Int) -> String
    public var isStraight: @Sendable (_ count: Int) -> String
    public var notStraightened: @Sendable (_ pages: [Int]) -> String
    /// Nothing on it says which way is straight.
    public var hasNoLines: String
    /// The Mac couldn't draw it.
    public var notDrawn: String
    public var moreCrooked: @Sendable (_ count: Int) -> String
    /// The same if nobody has looked at all pages, so that a number could be too small.
    public var othersCrooked: String
    /// Pages of which nobody can say whether they are crooked, after all others were straightened.
    public var tooFewLines: @Sendable (_ pages: [Int]) -> String
    /// Nothing was left to straighten, and there are such pages.
    public var noOtherCrooked: String
    /// The same without any.
    public var nothingElseCrooked: String
    public var straightenThem: String
    public var crop: String
    public var cropThis: String
    public var cropAll: @Sendable (_ count: Int) -> String
    /// Takes cropping back, also long after.
    public var removeCrop: String
    /// Opens all of them.
    public var glance: String
    /// Over all of them: their name, and how many there are with those that are left out.
    public var all: String
    public var allCount: @Sendable (_ count: Int, _ leftOut: Int) -> String
    /// Under them. While none is, it says how that is done.
    public var chosenPages: @Sendable (_ count: Int) -> String
    /// And what a click does there, in the row under the toolbar. Once some are chosen, a click alone would let go of them.
    public var clickAmongAll: @Sendable (_ hasChosen: Bool) -> String
    // The signs on a page and the buttons under all of them. The short ones are written under the buttons.
    public var turn: String
    public var delete: String
    public var more: String
    public var turnThese: @Sendable (_ count: Int) -> String
    public var leaveOutThese: @Sendable (_ count: Int) -> String
    /// What that means, for the tooltip.
    public var leaveOutHelp: @Sendable (_ count: Int) -> String
    public var deleteThese: @Sendable (_ count: Int) -> String
    /// The same for VoiceOver, with the number of the only page it is about.
    public var onPage: @Sendable (_ what: String, _ number: Int) -> String
    /// Where the pages lie that aren't in the copy.
    public var leftOut: String
    /// Over the pages, and what a press on it does.
    public var leftOutCount: @Sendable (_ count: Int) -> String
    public var leftOutGo: String
    /// Under their name, where they lie.
    public var leftOutNote: String
    /// In the head of the pages while some are chosen, and what the cross beside it does.
    public var chosenCount: @Sendable (_ count: Int) -> String
    public var letGo: String
  }

  public struct Margin: Sendable {
    public var margin: String
    public var use: String
    /// Writes today's date where a date is asked for.
    public var today: String
    public var putBack: String
    /// What the buttons of a note do, for VoiceOver: with what would be written, and the name of the blank.
    public var useNamed: @Sendable (_ value: String, _ blank: String) -> String
    public var saveNamed: @Sendable (_ blank: String) -> String
    public var othersNamed: @Sendable (_ blank: String) -> String
    public var putBackNamed: @Sendable (_ name: String) -> String
    public var fromDetails: @Sendable (_ value: String) -> String
    /// Keeps what was just typed, for other forms.
    public var save: String
    public var saveForLater: String
    public var savedForLater: String
    /// How many were kept that would fit, on the list of them.
    public var kept: @Sendable (_ count: Int) -> String
    /// As many as can be saved of one kind.
    public var savedIsFull: @Sendable (_ most: Int) -> String
    public var others: String
    public var editDetails: String
    /// Goes from one blank that the kept details fit to the next, and proposes them there.
    public var goThrough: @Sendable (_ count: Int) -> String
    /// While going through: writes what is proposed in all the others, and stops.
    public var useTheRest: String
    public var stop: String
    /// What the head says while going through, under how far it is: what the keys do at the blank in hand.
    public var returnUses: String
    public var typeThenReturn: String
    public var returnGoesOn: String
    /// The same for a large blank, where Return begins a line.
    public var typeThenTab: String
    public var tabGoesOn: String
    public var spaceTicks: String
    /// Everything else is done, and the line to sign is in hand.
    public var onlySignatureLeft: String
    /// For VoiceOver only, which reads no tooltips.
    public var deleteLeavesEmpty: String
    public var spaceSigns: String
    /// Somebody types there as if it were a blank.
    public var isLineToSign: String
    /// Goes on from a blank where something is typed or ticked.
    public var goOn: String
    /// The key that always does that, in its tooltip.
    public var goOnKey: String
    /// Puts what was proposed in the place of what is typed.
    public var useInstead: @Sendable (_ value: String) -> String
    /// Nothing belongs in a blank. It isn't counted any more then.
    public var leaveEmpty: String
    public var leaveEmptyNamed: @Sendable (_ blank: String) -> String
    /// The keys, in the tooltips of *Use* and *Leave empty*.
    public var useKey: String
    public var leaveEmptyKey: String
    /// How far going through has come: *4 of 30*.
    public var progress: @Sendable (_ place: Int, _ count: Int) -> String
    /// The same for VoiceOver, with the blank and its page.
    public var stopSaid: @Sendable (_ blank: String, _ page: String, _ place: Int, _ count: Int) -> String
    /// One box of a question, for VoiceOver.
    public var box: @Sendable (_ name: String, _ place: Int, _ count: Int, _ isTicked: Bool) -> String
    /// Two things that are said one after another, as sentences.
    public var said: @Sendable (_ first: String, _ second: String) -> String
    /// Why *Go through* is there: how many of what is left the kept details would fit.
    public var detailsFit: @Sendable (_ known: Int, _ left: Int) -> String
    /// Why *Sign* is there, when nothing else is left.
    public var signatureIsMissing: @Sendable (_ count: Int) -> String
    /// - Parameters:
    ///   - hasBegun: The same person has signed another line before.
    ///   - names: `Tenant`, if somebody else signs as well.
    public var signAll: @Sendable (_ count: Int, _ hasDates: Bool, _ hasBegun: Bool, _ names: [String]) -> String
    /// Several people sign, and nobody knows yet which line is the person's.
    public var sign: String
    public var signHere: @Sendable (_ names: [String]) -> String
    public var notAllNamed: String
    /// Several lines for one party on a page, which nobody can tell apart.
    public var linesFor: @Sendable (_ count: Int, _ party: String, _ hasBegun: Bool) -> String
    /// Under the button where it has no room for the name.
    public var asSigner: @Sendable (_ names: [String]) -> String
    /// Whose lines aren't signed, because somebody else has to.
    public var stayEmpty: @Sendable (_ names: [String]) -> String
    public var leftToFill: @Sendable (_ count: Int) -> String
    public var nextHint: String
    /// The same, when there is only one.
    public var oneHint: String
    /// What is blacked out and how many pages are left out, as a sentence. Nil if nothing is.
    public var held: @Sendable (_ areas: Int, _ pages: Int) -> String?
    /// The same as a label, in a list of documents.
    public var heldInShort: @Sendable (_ areas: Int, _ pages: Int) -> String?
    /// The same while some of the areas are black because of what the app found. It stays for as long as they are.
    public var heldAndFound: @Sendable (_ areas: Int, _ pages: Int) -> String
    /// A page that is left out and has no words to call it by.
    public var heldPage: String
    /// The form is filled in.
    public var done: @Sendable (_ isSigned: Bool, _ leftEmpty: Int) -> String
    /// Blanks that aren't counted, because nobody can tell whether they have to be filled in.
    public var stillEmpty: @Sendable (_ count: Int) -> String
    public var maybeNothing: @Sendable (_ count: Int) -> String
    /// With Fill in in hand, while pages are still looked through, and when nothing was found on any.
    public var looksForBlanks: String
    public var noBlanks: String
    public var clickToWrite: String
    /// On a margin where nothing lies.
    public var writeHere: String
    /// The page that is in view, on a document where nothing is to be filled in.
    public var position: @Sendable (_ page: Int, _ count: Int) -> String
    public var above: @Sendable (_ count: Int) -> String
    public var below: @Sendable (_ count: Int) -> String
    /// - Parameter place: The page, if it is another one than the one in view.
    public var further: @Sendable (_ place: String?) -> String
    public var waiting: String
    public var beingFilled: String
    public var blackedOut: String
    public var leftOut: String
    public var goHint: String
    /// Says that nothing belongs in a blank.
    public var ignore: String
    public var chosen: @Sendable (_ count: Int) -> String
    public var notCountedAnyMore: @Sendable (_ count: Int) -> String
    /// Of blanks that are meant for somebody else.
    public var markNotNeeded: String
    public var notNeeded: String
    public var choose: String
    public var chooseAll: String
    public var cancel: String
  }

  /// What is different from an earlier version.
  public struct Comparing: Sendable {
    public var compare: String
    public var choose: String
    public var button: String
    public var working: String
    public var found: @Sendable (_ count: Int) -> String
    public var from: @Sendable (_ name: String) -> String
    public var none: String
    public var noneDetail: @Sendable (_ name: String) -> String
    /// The other version can't be read.
    public var failed: @Sendable (_ name: String) -> String
    public var done: String
    public var added: String
    public var removed: String
    public var changed: String
    /// What a changed place said before, and what it says now.
    public var wasAndIs: @Sendable (_ before: String, _ now: String) -> String
  }

  /// One document as several files, and words as a table.
  public struct Splitting: Sendable {
    public var split: String
    public var button: String
    public var byChapter: @Sendable (_ files: Int) -> String
    public var every: @Sendable (_ pages: Int, _ files: Int) -> String
    public var working: String
    public var workingOn: @Sendable (_ number: Int, _ count: Int) -> String
    /// The same if something was changed meanwhile that has to be in all of them, and what that was.
    public var workingAgain: @Sendable (_ number: Int, _ count: Int) -> String
    public var blackedOut: String
    public var pagesChanged: String
    public var done: @Sendable (_ files: Int) -> String
    public var inFolder: @Sendable (_ name: String) -> String
    public var failed: String
    /// Why it failed if the pages or chapters that would be the others were left out meanwhile.
    public var onlyOneFile: String
    /// The names of the files leave out what is blacked out.
    public var renamed: String
    /// Some of the files are there all the same, because they couldn't be taken away again.
    public var someAreThere: @Sendable (_ files: [String], _ folder: String) -> String
    public var splitAnyway: String
    public var copyTable: String
    public var tableCopied: String
  }

  /// Page numbers, and a word that lies across every page.
  /// On the card that hangs from *View* in the title bar.
  public struct Card: Sendable {
    public var look: String
    public var goTo: String
    public var scroll: String
    public var onePage: String
    public var twoPages: String
    public var allPages: String
    /// For VoiceOver, of a way to look at the pages.
    public var isOn: String
    /// Where the menu says it in another way. Nil for what it calls it.
    public var titles: @Sendable (_ item: String) -> String?
    public var details: @Sendable (_ item: String) -> String?
  }

  /// Some pages become a PDF of their own.
  public struct Picking: Sendable {
    /// In the toolbar, with what it is for, and what to do then.
    public var tool: String
    public var toolHelp: String
    public var hint: String
    public var question: String
    /// Of the field with their numbers.
    public var numbers: String
    public var numbersHint: String
    public var problem: @Sendable (PickedNumbers.Problem, _ count: Int) -> String
    public var all: String
    public var none: String
    /// How many are picked, also when there are none, and the numbers of those among them that are left out otherwise.
    public var count: @Sendable (_ count: Int, _ leftOut: [Int]) -> String
    public var name: String
    public var save: String
    public var send: String
    public var saved: @Sendable (_ name: String) -> String
    /// Under a page that isn't in the copy otherwise.
    public var leftOut: @Sendable (_ number: Int) -> String
    /// Of a page, for VoiceOver.
    public var picked: String
  }

  public struct Labels: Sendable {
    /// The title of the panel, and its name for VoiceOver.
    public var numbers: String
    /// In the toolbar, where there is room for one word.
    public var numbersTool: String
    public var numbersHelp: String
    public var watermarkHelp: String
    /// Under the toolbar while the panel is open.
    public var numbersHint: String
    public var watermarkHint: String
    public var watermark: String
    public var usualWord: String
    /// Under the title: the pages show it while it is chosen.
    public var detail: String
    public var format: String
    /// Each ready-made way, as it begins on a document of so many pages.
    public var formats: @Sendable (LabelChoices.Format, _ count: Int) -> String
    /// The same on its first page, for a picture of it.
    public var example: @Sendable (LabelChoices.Format, _ count: Int) -> String
    /// The words of each, with `{n}` for the number and `{total}` for the last one.
    public var pattern: @Sendable (LabelChoices.Format) -> String
    /// When the words are one's own.
    public var own: String
    public var wordsName: String
    /// What stands in one's own words for the number of the page, and for the last one.
    public var number: String
    public var lastNumber: String
    /// Under the title, if a number is printed on the pages already.
    public var hasNumbers: String
    /// Opens the choices that few people need. How it stands is for VoiceOver.
    public var more: String
    public var isOpen: String
    public var isClosed: String
    public var angle: String
    public var across: String
    public var straight: String
    public var strength: String
    public var strengths: @Sendable (LabelChoices.Strength) -> String
    public var place: String
    public var side: String
    public var edges: @Sendable (LabelChoices.Edge) -> String
    public var sides: @Sendable (LabelChoices.Side) -> String
    public var distance: String
    /// The two small steps beside it.
    public var nearer: String
    public var further: String
    public var millimetres: String
    public var inches: String
    public var pages: String
    public var pageKinds: @Sendable (LabelChoices.Pages) -> String
    public var from: String
    /// Between the two numbers of a range.
    public var to: String
    /// The same for VoiceOver.
    public var toName: String
    public var start: String
    public var countLeftOut: String
    public var font: String
    public var matchPage: String
    public var macFont: String
    public var size: String
    public var points: @Sendable (CGFloat) -> String
    /// A watermark as large as the page allows.
    public var fits: String
    public var colour: String
    public var bold: String
    public var ground: String
    public var add: @Sendable (_ count: Int) -> String
    public var change: @Sendable (_ count: Int) -> String
    public var removeNumbers: String
    public var removeWatermark: String
  }

  /// Under the name of the file, when a copy is saved.
  public struct Saving: Sendable {
    public var format: String
    /// By *pdf*, *png*, *jpeg* and *heic*.
    public var formats: @Sendable (_ format: String) -> String
    public var size: String
    /// By *whole*, *smaller* and *smallest*.
    public var sizes: @Sendable (_ size: String) -> String
    public var notSmaller: @Sendable (_ name: String) -> String
    public var password: String
    public var noPassword: String
    /// The same once more, because nobody sees what they type.
    public var passwordAgain: String
    /// Of the two fields, for VoiceOver.
    public var passwordName: String
    public var passwordAgainName: String
    public var passwordHint: String
    /// Both were typed, and one of them has a slip in it.
    public var passwordsDiffer: String
    public var sharpness: String
    public var forScreen: String
    public var usual: String
    public var forPrint: String
    public var inFolder: @Sendable (_ pages: Int) -> String
  }

  public struct Look: Sendable {
    public var title: String
    public var workingTitle: String
    public var attentionTitle: String
    public var failedTitle: String
    /// Said while someone works, about something that stops every copy.
    public var cannotBeMade: String
    public var ready: String
    public var working: String
    /// The same once it has taken a while.
    public var progress: @Sendable (_ progress: LookProgress) -> String
    /// Where the copy is signed and by whom, if others sign as well: `Pages 2 and 4`, `Tenant`.
    public var signedAs: @Sendable (_ pages: String, _ names: [String]) -> String
    /// Who still has to sign, and how many more lines are empty for a party that has signed or that nobody knows.
    public var notSigned: @Sendable (_ names: [String], _ more: [(party: String?, count: Int)]) -> String
    /// The one thing to look at, in a sentence: blanks that wait, questions without an answer, lines without a name, and
    /// words that nobody sees.
    public var blanksEmpty: @Sendable (_ count: Int) -> String
    public var questionsOpen: @Sendable (_ count: Int) -> String
    /// - Parameter isOwn: They are certainly lines of the person's own.
    public var notSignedYet: @Sendable (_ pages: [Int], _ isOwn: Bool) -> String
    public var invisibleMessage: @Sendable (_ pages: [Int]) -> String
    /// What the button for the next step says.
    public var step: @Sendable (_ step: LookStep) -> String
    /// The copy is there, and couldn't leave.
    public var notSaved: String
    /// The same once the slip is gone, and nobody knows any more which one is meant.
    public var nameNotSaved: @Sendable (_ name: String) -> String
    public var notSent: String
    /// The copy is being written into a file.
    public var savingTitle: String
    public var saving: String
    /// The file is where the person said.
    public var saved: @Sendable (_ name: String, _ folder: String) -> String
    /// A copy was given to Mail, Messages or whatever else was chosen. Nobody can know here that it was sent.
    public var handedOver: @Sendable (_ service: String) -> String
    public var staysHereAsItIs: String
    public var send: String
    public var sendAnyway: String
    public var save: String
    public var saveAnyway: String
    public var print: String
    public var printAnyway: String
    public var tryAgain: String
    public var goBack: String
    public var needsLook: String
    /// The rows about every copy, and about those that have something of the kind.
    public var pages: String
    /// `3`, or `2 of 3`.
    public var pagesOf: @Sendable (_ count: Int, _ all: Int) -> String
    public var signed: String
    public var nobody: String
    public var blanksLeft: String
    public var leftEmpty: @Sendable (_ count: Int, _ isAll: Bool) -> String
    public var noAnswer: String
    public var questions: @Sendable (_ count: Int) -> String
    public var invisible: String
    public var size: String
    public var bytes: @Sendable (_ bytes: Int, _ fitsInAnEmail: Bool) -> String
    /// `Page 2`, `Pages 1 and 2` or `5 pages`.
    public var pageNames: @Sendable (_ pages: [Int]) -> String
    public var more: String
    /// The rows about what isn't in the copy.
    public var blackedOut: String
    /// - Parameter isGone: All of it was looked for, and none of it can be read anywhere in the copy.
    public var areas: @Sendable (_ count: Int, _ isGone: Bool) -> String
    public var whitedOut: String
    public var places: @Sendable (_ count: Int) -> String
    public var leftOut: String
    /// The name of the row for words that are blacked out in one place and stand in another.
    public var alsoWritten: String
    /// - Parameter text: Nil if it is about several.
    public var alsoWrittenMessage: @Sendable (_ text: String?, _ pages: [Int]) -> String
    /// Only a part of what was blacked out is left, such as a family name.
    public var alsoWrittenPart: @Sendable (_ part: String, _ pages: [Int]) -> String
    public var behind: Behind
    /// The name of a copy that has only these pages.
    public var part: @Sendable (_ name: String, _ pages: [Int]) -> String
    /// What a copy is called whose document has a name that is blacked out in it, all of it.
    public var nameless: String
    /// What follows the name of a copy that has something blacked out, so that nobody takes it for the one without.
    public var nameOfBlackedOut: String
    /// The name of the row with the name of the copy, and what a press on it does.
    public var name: String
    public var changeName: String
    /// The document is called something that is blacked out in it, and the copy isn't any more.
    public var nameSays: @Sendable (_ says: [String]) -> String
    /// Somebody has typed it again.
    public var nameStillSays: @Sendable (_ says: [String]) -> String
    public var nameOfCopy: String
    /// Nobody could look on these pages for what is blacked out.
    ///
    /// - Parameter leftOut: Whether a page that is left out, and has no number, is one of them.
    public var notRead: @Sendable (_ pages: [Int], _ leftOut: Bool) -> String
    /// Pages that were dragged out of the window, and weren't written.
    public var staysHere: @Sendable (_ pages: [Int]) -> String
    /// Opens the last look because of that.
    public var lookAtIt: String
  }

  /// What a PDF has that a copy of it can't take along.
  public struct Behind: Sendable {
    /// The name of the row that lists it.
    public var row: String
    public var links: String
    public var contents: String
    public var comments: String
    public var fields: String
    public var attachments: String
    public var signature: String
    public var password: String
  }

  /// A place where a signature stands in a document: *Nora Ellis, page 2*.
  public struct SignedPlace: Equatable, Sendable {
    /// Who is named there, or for which party the line is. Nil if nobody is.
    public var name: String?
    /// Their numbers, from 1.
    public var pages: [Int]

    public init(name: String?, pages: [Int]) { (self.name, self.pages) = (name, pages) }
  }

  /// Where another line is, seen from the one in hand.
  public enum Side: Equatable, Sendable { case above, below, beside }

  public struct Signature: Sendable {
    // The pad.
    public var title: String
    public var anotherTitle: String
    public var explanation: String
    public var fingerExplanation: String
    public var eraserExplanation: String
    /// What becomes of a name that is written, where it is wanted for a line, for a page or for several lines, and where
    /// nobody has said yet.
    public var goesOnLine: @Sendable (_ page: Int, _ lasts: Bool) -> String
    public var goesOnPage: @Sendable (_ page: Int, _ lasts: Bool) -> String
    public var goesOnLines: @Sendable (_ count: Int, _ lasts: Bool) -> String
    public var isKept: @Sendable (_ lasts: Bool) -> String
    /// No more can be kept.
    public var full: @Sendable (_ most: Int) -> String
    public var useFinger: String
    public var cancel: String
    public var clear: String
    /// The two parts of the switch, and what VoiceOver calls it.
    public var write: String
    public var erase: String
    public var inHand: String
    public var undo: String
    /// It goes on a line at once.
    public var signWithThis: String
    public var keep: String
    public var pad: String
    public var emptyPad: String
    public var drawn: @Sendable (_ strokes: Int) -> String
    /// Between those that are kept and the line to write on.
    public var orNew: String
    public var keptName: @Sendable (_ number: Int) -> String
    public var delete: String
    /// Draws the first one, where none is kept yet.
    public var first: String
    public var noneKeptDetail: String
    /// The same while nothing can be kept for longer.
    public var noneKeptForNowDetail: String
    public var new: String
    /// What VoiceOver calls the picture of it in the toolbar.
    public var inUse: String
    public var drawName: String
    public var another: String

    // The question who signs.
    public var whoSigns: String
    public var lineSays: @Sendable (_ name: String) -> String
    public var lineIsFor: @Sendable (_ party: String, _ last: String) -> String
    public var signedNextToIt: @Sendable (Side) -> String
    /// Nobody can say yet who signed on that page.
    public var signedUnread: @Sendable (_ page: Int) -> String
    public var place: @Sendable (SignedPlace) -> String
    /// What VoiceOver says for one that is kept.
    public var choice: @Sendable (_ places: [SignedPlace]) -> String
    public var choiceHint: String
    public var drawAnother: String
    public var moreBelow: String
  }

  public struct Password: Sendable {
    public var title: String
    public var explanation: String
    public var wrong: String
    public var field: String
    public var open: String
  }

  public struct Empty: Sendable {
    /// Each line of the headline.
    public var headline: [String]
    public var explanation: String
    public var open: String
    public var openKey: String
    /// Over the form that the app draws itself, for whoever has opened nothing yet.
    public var newHere: String
    /// What it is.
    public var practiceLine: String
    /// Opens it.
    public var practice: String
    public var drop: String
    /// While a file takes a moment, with its name.
    public var opening: @Sendable (String) -> String
    /// Over what was open last.
    public var recents: String
  }

  public struct Details: Sendable {
    public var title: String
    public var explanation: String
    /// The same while nothing can be kept for longer.
    public var forNowExplanation: String
    public var name: String
    /// Parts of it, if they were saved by themselves.
    public var givenName: String
    public var familyName: String
    public var phone: String
    public var email: String
    public var address: String
    public var city: String
    public var postcode: String
    public var birthDate: String
  }

  public struct Settings: Sendable {
    public var settings: String
    public var details: String
    public var signatures: String
    public var signaturesExplanation: String
    public var kept: String
    public var keptExplanation: String
    public var keptForNowExplanation: String
    public var nothingKeptDetail: String
    /// What a press on a document does, for VoiceOver.
    public var openHint: String
    /// Over a long list, and what it says if nothing is called that.
    public var search: String
    public var noneFound: String
    public var forget: String
    public var forgetNamed: @Sendable (_ name: String) -> String
    public var forgetEverything: String
    public var everythingSummary: @Sendable (_ documents: Int, _ signatures: Int, _ details: Int) -> String
    public var forgetQuestion: @Sendable (_ name: String) -> String
    public var forgetDocumentGoes: [String]
    /// What was done on the same file at another time, or on the version before it, goes with it.
    public var forgetOtherWork: @Sendable (_ count: Int) -> String
    public var forgetDocumentStays: @Sendable (_ isOpen: Bool) -> String
    /// What can't be opened any more. The messages about damage call it that too.
    public var setAside: String
    public var setAsideDetail: String
    public var forgetSetAside: String
    public var forgetSetAsideQuestion: String
    public var forgetSetAsideGoes: [String]
    public var forgetSetAsideStays: String
    public var everythingQuestion: String
    public var everythingGoes: @Sendable (_ documents: Int, _ signatures: Int, _ details: Int) -> [String]
    /// Goes before that if what was saved can't be opened right now, so nobody can say how much it is.
    public var everythingClosed: String
    public var everythingStays: @Sendable (_ open: Int) -> String
    public var signatureQuestion: String
    public var signatureGoes: String
    public var signatureStays: String
    public var goes: String
  }
}
