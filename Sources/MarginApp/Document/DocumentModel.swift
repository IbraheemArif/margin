import AppKit
import MarginCore
import MarginUI
import Observation
import PrivateStore

/// A document being worked on: the one place that says what is so.
///
/// The desk, the margin, the pages at the left, the toolbar and the menus all show this and ask it for
/// changes. None of them keeps anything of its own that could disagree with it.
@MainActor
@Observable
public final class DocumentModel {
  public let name: String
  public var url: URL { file.url }
  /// Only `change` and `adjust` change it, because everything else that is known has to follow.
  public private(set) var packet: Packet
  /// The pages without what is on them. It changes far less often than `packet`, so whoever only
  /// shows which pages there are isn't disturbed by every stroke.
  public private(set) var faces: [PageFace] = []
  /// The same of the pages that aren't in the copy.
  private(set) var stayingFaces: [PageFace] = []

  // MARK: In hand

  public internal(set) var tool: HandTool? {
    didSet {
      if tool != oldValue { tookFillItself = false }
      if oldValue == .sign, tool != .sign { takenSignature = nil }
    }
  }
  /// The app took Fill in by itself, and nobody has pressed it or used it since.
  @ObservationIgnored var tookFillItself = false
  /// What the tools draw, write and cover with. `options` is what the toolbar shows.
  public internal(set) var inHand = ToolOptions()
  /// What the pen, the highlighter and the shapes were like when each was in hand last.
  @ObservationIgnored var otherInks: [DrawShape.Kind: DrawOptions] = [
    .highlighter: DrawOptions(shape: .highlighter, colour: .yellow), .shape: DrawOptions(shape: .box),
  ]
  /// Whether the colour that isn't in hand covers words or areas. White out begins with areas.
  @ObservationIgnored var otherCovering = BlackOutMode.area
  /// The stamp that was taken last.
  var stampWord: String?
  public internal(set) var selectedMarks: Set<Mark.ID> = [] {
    didSet { if selectedMarks != oldValue { seenBeforeDeleting = [] } }
  }
  /// Those of them that could be seen when somebody pressed Delete. See `deleteSelectedInSight()`.
  @ObservationIgnored var seenBeforeDeleting: Set<Mark.ID> = []
  /// Words on the pages themselves. Either they are selected or marks are.
  public internal(set) var wordSelection: WordSelection?
  public internal(set) var selectedPages: Set<Page.ID> = []
  /// The page in the middle of the window.
  public internal(set) var currentPage: Page.ID?
  /// The blank being filled in, or a line about to be signed.
  public internal(set) var activeBlank: BlankPlace?
  /// The text being typed on a page.
  public internal(set) var typing: Typing?
  /// Somebody goes through every blank that waits, one after another. See `goThrough()`.
  public internal(set) var goingThrough: GoingThrough?
  /// The blank that the paper went to before the words round it were read. See `labelCame(on:)`.
  @ObservationIgnored var labelAwaited: BlankPlace?
  /// That is over, and nothing else was begun since. The margin stays to say how things stand.
  @ObservationIgnored var hasGoneThrough = false
  /// When the last blank was reached. See `takesLetters(_:)`.
  @ObservationIgnored var arrivedAt = Date.distantPast
  /// Letters were typed at the line to sign or at a question, where they go nowhere.
  @ObservationIgnored var hasStrayLetters = false
  /// When a letter was last taken away, or a blank left with Delete, if nothing else was pressed since.
  @ObservationIgnored var letterTakenAt: Date?
  /// Blanks that nobody has to fill in, and that somebody was at.
  @ObservationIgnored var looked: Set<BlankPlace> = []
  /// What was just kept for other forms was typed there, and its note says so.
  @ObservationIgnored var justKept: BlankPlace?
  /// A question was only just answered. See `letOffersWait()`.
  @ObservationIgnored var offersWait = false
  /// The note the pointer is on.
  public internal(set) var pointedNote: NoteTarget?
  /// The blank whose printed words the pointer is on.
  @ObservationIgnored var pointedByWords: BlankPlace?
  /// The box that the last press ticked, if that was on its printed words. See `takeBackTickByWords()`.
  @ObservationIgnored var boxPressedByWords: BlankPlace?

  // MARK: Read from the pages

  // The margin and the toolbar say what follows from these. Each tells by itself which pages it is about once it is
  // different, so none can be changed and forgotten. Something new that `facts(of:)` looks at has to do the same.

  /// As they were found on each page. Whoever shows them asks `blanks(on:)`.
  @ObservationIgnored private(set) lazy var blanks = FoundOnPages<[FormBlank]> { [weak self] pages in
    for page in pages { self?.formStyles[page] = nil }
    self?.know(pages)
  }
  /// Pages that lean, as they looked when that was seen.
  @ObservationIgnored private(set) lazy var crooked = FoundOnPages<Page.Look> { [weak self] in self?.know($0) }
  @ObservationIgnored var leansSeen = LeansSeen()
  public internal(set) var blankChanges = WorkState.Blanks() {
    didSet { know(blankChanges.pages(otherThanIn: oldValue)) }
  }
  /// See `WorkState.earlierMarks`.
  @ObservationIgnored var earlierMarks: Set<Mark.ID> = [] { didSet { know(blankPages) } }
  /// How answers look, if somebody chose that.
  var formLook = FormLook() { didSet { if formLook != oldValue { know(blankPages) } } }
  /// What others wrote in each file.
  var comments: [ObjectIdentifier: [Int: [PageComment]]] = [:] {
    didSet { know(pages(withOtherCommentsThan: oldValue)) }
  }
  var chapters: [ObjectIdentifier: [Chapter]] = [:] { didSet { known.contentsAreOther() } }
  /// What each step of undo about blanks says, see `count`.
  @ObservationIgnored var blankSteps: [UUID: BlankStep] = [:]
  public internal(set) var find = FindState() { didSet { findChanged(from: oldValue) } }
  public internal(set) var foundPlaces: [FoundPlace] = []
  /// The first line on pages that are held back.
  public internal(set) var pageTitles: [Page.ID: String] = [:] { didSet { known.contentsAreOther() } }

  // MARK: Known of the pages

  /// What the margin, the toolbar and the menus have to know about each page. See `know`.
  @ObservationIgnored let known = KnownPages()
  /// What was made of that last, for as long as it stays the same.
  @ObservationIgnored var keptOffer = Offered()
  @ObservationIgnored var keptSigners: KeptSigners?
  @ObservationIgnored var keptLabels: [Page.ID: Labels] = [:]
  @ObservationIgnored var looseNotes: [LooseNotes: PageNotes] = [:]
  @ObservationIgnored var keptContents: (change: Int, lines: [ContentsLine])?
  @ObservationIgnored var keptWidth: CGFloat?

  // MARK: Said to the person

  /// What is said in the window that shows it. Until it is in one, what there is to say is kept here.
  @ObservationIgnored private(set) var messages = Messages()
  /// Whether earlier work belongs to this document, which only the person can say.
  public internal(set) var question: WorkQuestion? {
    didSet {
      sayQuestion()
      if oldValue != nil, question == nil { letOffersWait() }
      if (oldValue == nil) != (question == nil) { desk?.handChanged() }
    }
  }
  /// The works it is about, until someone has answered. Closing the question isn't an answer.
  @ObservationIgnored var unanswered: [DocumentID] = []
  public internal(set) var sheet: DocumentSheet? {
    didSet {
      if asksForFolder, sheet != oldValue { asksForFolder = false }
      letOfferWait()
      guard sheet == nil else { return }
      let waiting = afterSheet
      afterSheet = []
      for next in waiting { next.resume() }
    }
  }
  /// Whether the copy is meant to be sent or saved.
  public internal(set) var aim = LastLook.Aim.send
  /// How far it is, if it takes a while.
  public internal(set) var lookProgress: LookProgress?
  /// What the rows of the last look will be called. It is worked out once, when the copy is begun.
  public internal(set) var lookLines: [String] = []
  /// Over the last look it is asked where finished PDFs go.
  var asksForFolder = false { didSet { if !asksForFolder { asksOnlyForFolder = false } } }
  /// It was asked from the quiet line under the buttons, and the answer doesn't save the copy.
  @ObservationIgnored var asksOnlyForFolder = false
  /// Why the copy in the last look couldn't leave.
  public internal(set) var lookProblem: Words.Saying?
  /// The name of the copy in the last look, unless it only goes to the printer.
  var naming: NameInQuestion?
  /// A name that was typed in a last look which has led away to something that was missing. See `goOn(with:)`.
  @ObservationIgnored var nameToGoOnWith: TypedName?
  /// What was handed over from this window, by its name, so that another version never goes out under the same one.
  @ObservationIgnored var handedOver: [String: [Page]] = [:]
  /// Pages that were dragged out and weren't written, as the message says it.
  @ObservationIgnored var staying: [Page.ID] = []
  /// Pages that a file was made of, and that nobody could read.
  @ObservationIgnored var unlooked: [Page.ID] = []
  public internal(set) var sentAt: Date?

  /// Keeps all of this, and says how much of it is safe.
  public let saver: Saver
  /// The document as it was opened, with nothing done to it.
  @ObservationIgnored let file: ReadFile
  /// What it was right after it was joined from several files. Nil if it begins as its own file.
  @ObservationIgnored var beginning: Packet?
  /// What only this window knows about each step of *Revert to Original*, for Undo and Redo.
  @ObservationIgnored var reverts: [UUID: Reverted] = [:]
  /// The work before a revert is being kept apart, and nothing else is reverted meanwhile.
  @ObservationIgnored var isReverting = false
  /// What its own pages come from, as the work that is kept calls it.
  @ObservationIgnored var origin: ContentDigest
  /// Something was done before it was opened this time.
  @ObservationIgnored var hadWork = false
  /// The work that all of this was brought from.
  @ObservationIgnored var continued: DocumentID?
  @ObservationIgnored var continuedAt: Date?
  /// Nothing proves that this is the last state there was. It is said each time until something is done.
  @ObservationIgnored var mayBeOlder = false
  /// When something was last done.
  @ObservationIgnored var changedAt: Date?
  /// What each page of the PDF says, as soon as it was read.
  @ObservationIgnored var likenesses: [PageLikeness?] = []
  @ObservationIgnored var recognising: Task<Void, Never>?
  /// See `OpenedDocument`.
  @ObservationIgnored private(set) var asks = false
  @ObservationIgnored private var isFresh = false
  /// Other work on this very file, the last one first.
  var earlier: [EarlierWork] = []
  /// How much other work goes with this one if it is forgotten.
  var otherWork = 0
  /// What was written on the signature pad and neither kept nor cleared. It is there again the next time, until the
  /// window closes, and is never written to the disk.
  var padInk: [InkStroke] = []
  var hasInk: Bool { !padInk.isEmpty }
  /// Whether a file is open in any window, or was added to what is open there.
  @ObservationIgnored var isOpenSomewhere: (URL) async -> Bool = { _ in false }
  /// Another window may have the document that was asked for. Returns false if none has.
  @ObservationIgnored var onOpenElsewhere: (DocumentID) -> Bool = { _ in false }
  /// Opens the Mac's window for choosing a name and a place, after the folder for finished PDFs couldn't be used.
  @ObservationIgnored var onChoosePlace: () -> Void = {}
  /// Shows a file in Finder.
  @ObservationIgnored var onReveal: (URL) -> Void = { _ in }
  @ObservationIgnored let engines: Engines
  @ObservationIgnored let person: Person
  @ObservationIgnored let texts: PageTexts
  /// Draws what the model says. It is told at once, so that nothing it shows is a frame late.
  @ObservationIgnored public weak var desk: (any DeskShowing)?
  /// Those who wait until no sheet is open.
  @ObservationIgnored var afterSheet: [CheckedContinuation<Void, Never>] = []
  @ObservationIgnored private(set) var isClosed = false
  @ObservationIgnored let links = PageLinks()
  @ObservationIgnored var readLooks: [Page.ID: Page.Look] = [:]
  @ObservationIgnored var reading: Task<Void, Never>?
  /// Someone picked up Fill in or Sign, or something was filled in before.
  @ObservationIgnored var blanksAreAsked = false { didSet { followShowing() } }
  /// Somebody wants to fill something in, and looking for the places takes longer than anyone would notice.
  var looksForBlanks = false
  /// The pad is open because every line is to be signed.
  @ObservationIgnored var signsAll = false
  /// The signature that is in hand because somebody has taken it from the pad or from *Yours*, and not used it yet. Once it
  /// is put down nobody means it any more.
  @ObservationIgnored var takenSignature: StoredSignature.ID?
  /// Those that took the place of another one when a line was signed. They are forgotten with the window.
  @ObservationIgnored var chosenSignatures: [ChosenSignature] = []
  /// The line that somebody has clicked while a page with a signature on it was still to be read. See `read(_:before:)`.
  @ObservationIgnored var lineToDecide: BlankPlace?
  /// What is being put on the pages one after another, see `walk`.
  @ObservationIgnored var stepsLeft: [WalkStep] = []
  @ObservationIgnored var walking: Task<Void, Never>?
  @ObservationIgnored var walkDone: (@MainActor () -> Void)?
  /// One step about thousands of places, while it is worked out. See `change(many:)`.
  @ObservationIgnored var largeStep: LargeStep?
  /// One of the saved things, until someone clicks where it should go.
  public internal(set) var carried: SavedThing.ID?
  @ObservationIgnored var toolBeforeCarrying: HandTool?
  /// All pages are shown at a glance, over everything else.
  public internal(set) var gridIsOpen = false {
    didSet {
      if gridIsOpen != oldValue { gridHand = GridHand(page: gridIsOpen ? currentPage : nil) }
      // On the paper nobody would see that a command is still about those that were chosen here.
      if !gridIsOpen, oldValue { select(pages: []) }
      if !gridIsOpen { putAwayPicking() }
    }
  }
  /// Some of them are picked there for a PDF of their own.
  var picking: Picking?
  /// What was picked when they were left, for the next time in this window.
  @ObservationIgnored var lastPicking: Picking?
  /// The page there that the keys are at.
  var gridHand = GridHand()
  /// While someone decides what is kept of a page.
  var cropping: CropFrame?
  /// What was found to be private, while somebody looks at it.
  var hiding: Hiding?
  /// What was blacked out from its list last.
  var blackedOut: BlackedOut?
  /// The pages among which that was looked for. Nil if nobody knows it any more.
  var searchedPages: Set<Page.ID>?
  /// What stays readable on purpose, for every later look. Only the window knows it.
  @ObservationIgnored var leftReadable = LeftReadable()
  /// The pages it was found on, as they were then.
  @ObservationIgnored var hidingPages: [Page.ID: Page] = [:]
  /// From another version, while the two are compared.
  var differences: [Difference] = []
  @ObservationIgnored var comparing: Task<Void, Never>?
  /// How the pages looked when they were compared.
  @ObservationIgnored var comparedLooks: [Page.ID: Page.Look] = [:]
  /// Page numbers or a watermark, while someone decides how they look. The pages show it all the while.
  package var labels: LabelChoices? {
    didSet {
      guard labels != oldValue else { return }
      if !labelsAreMatched { labelsAreChosen = labels != nil && oldValue != nil }
      showLabels()
    }
  }
  /// What the panel knows about the pages, and where somebody was before it opened.
  var labelFacts = LabelFacts()
  @ObservationIgnored var labelsBegan: LabelsBegan?
  /// Something was chosen or typed in the panel, and it wasn't only opened.
  @ObservationIgnored private(set) var labelsAreChosen = false
  /// Set while they only take on the font of the pages.
  @ObservationIgnored var labelsAreMatched = false
  /// What was typed into the panel, shown on the pages once typing pauses.
  @ObservationIgnored var showingLabels: Task<Void, Never>?
  /// Set while what is typed is taken.
  @ObservationIgnored var labelsWait = false
  /// Printed words that were made editable, until typing ends.
  @ObservationIgnored var rewriting: Rewriting?
  /// How many pages lie side by side.
  public internal(set) var columns = 1
  /// One page has the window for itself, and the next one takes its place.
  public internal(set) var isPaged = false
  /// Contents or notes are open in the place of the margin.
  public internal(set) var indexTab: IndexTab?
  /// Someone closed the list of what was found, and only wants the arrows.
  var foundListIsClosed = false
  @ObservationIgnored var straightening: Task<Void, Never>?
  @ObservationIgnored var hidingKind: Task<Void, Never>?
  /// Copies that are being written into a file, also after their last look was closed.
  var saves: [CheckedCopy.ID: Task<Void, Never>] = [:] { didSet { followSaves(from: oldValue) } }
  /// Those that take longer than anybody would wait without a word.
  var slowSaves: Set<CheckedCopy.ID> = []
  /// Until that is known of the others.
  @ObservationIgnored var savePatience: [CheckedCopy.ID: Task<Void, Never>] = [:]
  /// Tools for developers make a slow disk here. It is called aside, before a copy is written.
  @ObservationIgnored var waitForDisk: @Sendable () -> Void = {}
  /// How many files couldn't be written since the document was opened.
  @ObservationIgnored var failedWrites = 0
  @ObservationIgnored var splitting: Task<Void, Never>?
  /// The pages that were to be split, while somebody decides about words that can still be read in a part.
  @ObservationIgnored var splitInQuestion: SplitInQuestion?
  /// What is being written in the margin.
  var remark: RemarkInHand?
  @ObservationIgnored var saidNotesStay = false
  @ObservationIgnored var quotes: [Mark.ID: (areas: [CGRect], covers: [Blackout], text: String)] = [:]
  /// Whether the column of saved things is shown.
  public internal(set) var yoursIsOpen = false
  /// Whether the pages at the left are shown. A new window begins as the last one was left.
  public internal(set) var pagesAreOpen = Settled.pagesAreOpen
  /// There is room for the pages and the saved things beside each other, and for paper that can be read.
  var leftHasRoom = true
  /// How large they are shown, which depends on the window.
  var pagesSize = PagesSize.usual
  /// What someone chose about the margin here.
  var marginRule = MarginRule()
  /// What someone chose for new texts. In everything else they look like the print beside them.
  @ObservationIgnored var textIsOwn: Set<TextChoice> = []
  /// The print beside the blanks of each page, for as long as it looks the same.
  @ObservationIgnored var formStyles: [Page.ID: (look: Page.Look, style: PrintedStyle?)] = [:]
  /// Blanks whose notes are chosen, to say something of all of them at once.
  var chosenNotes: Set<BlankPlace> = []
  @ObservationIgnored var lastChosen: BlankPlace?
  /// One that is being dragged.
  @ObservationIgnored var dragged: SavedThing.ID?
  /// Pages that are so clearly forms that nobody has to ask first.
  @ObservationIgnored var clearForms: Set<Page.ID> = [] { didSet { followShowing() } }
  /// Tab was pressed before any blank was known. See `waitForBlank()`.
  @ObservationIgnored var early: EarlyTyping?
  @ObservationIgnored var typedEarly = Date.distantPast
  /// Whether the blanks that were found were shown, the last time that was looked at.
  @ObservationIgnored var showedBlanks = false
  /// Pages whose blanks nobody looked for yet, because that takes a moment.
  @ObservationIgnored var unreadForms: Set<Page.ID> = []
  /// Pages that are being looked through for blanks, or will be.
  @ObservationIgnored var lookedThrough: Set<Page.ID> = []
  @ObservationIgnored var finding: Task<Void, Never>?
  /// What was found in print. `foundPlaces` also has what was written on the pages.
  @ObservationIgnored var foundPrinted = FoundWords()
  /// Where to begin to look, until the person goes somewhere else.
  @ObservationIgnored var findStart: Page.ID?
  /// What was looked for last, and where that had led when Find was closed.
  @ObservationIgnored var lastFind: (text: String, place: FoundPlace?)?
  /// The place that is counted is the next one from here on, and nobody has gone there yet.
  @ObservationIgnored var isBeforeFound = false
  /// Whether it was said which pages can't be searched, since Find was opened.
  @ObservationIgnored var saidUnread = false
  @ObservationIgnored var sending: Task<Void, Never>?
  /// Which copy that is.
  @ObservationIgnored var copyBegun: UUID?
  /// Only while the pages of a large step come back.
  @ObservationIgnored var wordsAside: WordsAside?
  @ObservationIgnored var checked: CheckedCopy?
  /// What was found elsewhere as well, and what became of it.
  @ObservationIgnored var offers: [SameElsewhere] = []
  /// How each page was when it was looked at for them, and who is looking once more.
  @ObservationIgnored var offerSeen: [Page.ID: SameElsewhere.Seen] = [:]
  @ObservationIgnored var offerLook: Task<Void, Never>?
  /// How many places it said, from the moment when it was pressed until they are covered.
  @ObservationIgnored var offerPressed: Int?
  /// The pages that were changed while something is offered, by what decides which words can be read on them.
  @ObservationIgnored var readable: [Page.ID: Readable] = [:]
  /// Why no copy can have what is blacked out here, as it was said last.
  @ObservationIgnored var limit: Problem?
  /// Whether it was said once what to do with Sign in hand.
  /// Nil if all pages go.
  @ObservationIgnored var sendingOnly: [Page.ID]?
  /// What is said while files are being read, for each time that some are added. See `insert(_:at:goesThere:besides:joins:)`.
  @ObservationIgnored var addings: Set<String> = []
  /// Shows the print panel.
  @ObservationIgnored var onPrint: (CheckedCopy, CopyName) -> Void = { _, _ in }
  @ObservationIgnored var heldNames: [String: String] = [:]
  /// What was held back since the document was opened, the last one at the end.
  @ObservationIgnored var heldInOrder: [HeldItem.ID] = []
  @ObservationIgnored var heldBefore: [Page.ID: [HeldItem.ID]] = [:]
  @ObservationIgnored var typingPace = TypingPace()
  @ObservationIgnored var stylePace = TypingPace()
  @ObservationIgnored var restyling: Restyling?
  /// The text being typed as it was last on the page, or how it will begin. While it has no
  /// letters it isn't a mark on the page, and what is typed next goes where it was and looks like it.
  @ObservationIgnored var draft: Mark?
  /// The smaller picture of the first page, for the list of recent documents.
  @ObservationIgnored var cover: (() -> Data?)?
  /// Waits until that shows the page as it is now.
  @ObservationIgnored var finishCover: (() async -> Void)?
  /// Where the person is reading.
  @ObservationIgnored var readingPlace: (() -> WorkState.Place?)?
  /// The same when it was kept last, for the next time the document is opened.
  @ObservationIgnored var keptPlace: WorkState.Place?
  @ObservationIgnored public let outbox: Outbox

  public init(_ document: OpenedDocument, engines: Engines, person: Person, outbox: Outbox) {
    file = document.file
    name = file.url.deletingPathExtension().lastPathComponent
    origin = file.digest
    packet = file.packet
    saver = Saver(file.opened, in: engines.keeper)
    self.engines = engines
    self.person = person
    self.outbox = outbox
    texts = PageTexts(engines.pages)
    currentPage = packet.pages.first?.id
    saver.content = { [weak self] in self?.contentToKeep }
    saver.onProblem = { [weak self] in self?.savingFailed($0) }
    heldNames = document.heldNames
    (asks, isFresh) = (document.asks, document.isFresh)
    use(document.found)
    faces = packet.pages.map(PageFace.init)
    stayingFaces = heldPages.map(PageFace.init)
    // Unless it was looked at already with the work that came back.
    if known.totals.pages == 0 { know(faces.map(\.id), isOther: true) }
    texts.onRead = { [weak self] in self?.wordsWereRead(on: $0) }
    if let problem = document.problem { couldNotRestore(problem) }
    engines.keeper.add(self)
  }

  // MARK: Changing it

  /// Changes the pages. What can't be done is said in the window, and leaves everything as it was.
  ///
  /// `moves` is true if the person should see things go from where they were to where they are now.
  @discardableResult
  func change(moves: Bool = false, _ work: (inout Packet) throws -> Void) -> Bool {
    messages.goOn()
    let sent = sentAt == nil ? nil : packet.pages
    let (changes, problem) = edit(work)
    // What was sent is no longer what is here.
    if let sent, !packet.pages.showTheSame(as: sent) { sentAt = nil }
    // What couldn't be done is of no interest any more once something else was. Nor is a copy that
    // failed: the next one is of other pages.
    if let problem { show(problem) } else { [Self.changing, Self.noCopy].forEach(unsay) }
    // A part may have been done. The desk shows the packet, whatever is in it now.
    showChange(changes, moves: moves)
    keepSoon()
    return problem == nil
  }

  /// The same for what isn't something that the person did, such as page numbers that are only tried. Nothing is said about
  /// it, and it isn't kept because of that.
  func adjust(_ work: (inout Packet) -> Void) {
    showChange(edit(work).changes, moves: false)
  }

  /// What was read under black is written down. That is no change that anybody made.
  func learn(_ work: (inout Packet) -> Void) -> PageChanges {
    func both(_ packet: inout Packet) -> PageChanges {
      work(&packet)
      return packet.takeChanges()
    }
    return both(&packet)
  }

  /// Puts other pages in the place of all of these, as when earlier work comes back. Nothing that was known is true then
  /// until the changes are shown.
  func replacePages(with new: Packet) -> PageChanges {
    // It has been finished by now. If it hasn't, it is about pages that are gone, and must never come over these.
    largeStep?.task.cancel()
    largeStep = nil
    packet = new
    known.forget()
    return packet.everything
  }

  /// Changes the pages and says which ones are different then. Whoever watches the packet hears of it once.
  private func edit(_ work: (inout Packet) throws -> Void) -> (changes: PageChanges, problem: (any Error)?) {
    finishLargeStep()
    func both(_ packet: inout Packet) -> (PageChanges, (any Error)?) {
      var problem: (any Error)?
      do { try work(&packet) } catch { problem = error }
      return (packet.takeChanges(), problem)
    }
    return both(&packet)
  }

  /// Everything that goes along with the pages follows them, and looks only at those that are different.
  func showChange(_ changes: PageChanges, moves: Bool) {
    let changes = changes.and(lookBesideBlack(on: changes.pages)).and(learnWhatIsCovered())
    let before = changes.isOtherOrder ? faces.map(\.id) : nil
    let isOtherPages = followFaces(changes)
    // What was selected may lie somewhere else now, or say something else.
    if isOtherPages { wordSelection = nil }
    know(changes.pages, isOther: changes.isOtherOrder)
    dropWhatIsGone(from: before)
    // Of a blank that was just found not to be needed, whoever said so goes on to the next one.
    if goingThrough != nil, before != nil || activeBlank.flatMap(blank(at:)) != nil { stopsMayBeOther() }
    if let typedMark { draft = typedMark }
    followHeldBack(changes.pages)
    if changes.isOtherOrder { followPicking() }
    if canReadOtherWords(after: changes) { updateOffer() }
    followLimits()
    followFound(isOtherPages: isOtherPages, changes.pages)
    followSplitting()
    followComparing(changes.pages)
    desk?.documentChanged(changes, moves: moves)
    if hidingIsOutdated(by: changes.pages) {
      endHiding()
      let words = Words.current.hiding
      say(words.outdated, words.outdatedMeans, id: "hiding")
    }
    if isOtherPages {
      readNewPages()
      readTitles()
      readChapters()
      readComments()
    }
  }

  /// Returns whether there are other pages now, or any of them looks different.
  private func followFaces(_ changes: PageChanges) -> Bool {
    if changes.isOtherOrder {
      let staying = heldPages.map(PageFace.init)
      if stayingFaces != staying { stayingFaces = staying }
      let now = packet.pages.map(PageFace.init)
      guard now != faces else { return false }
      faces = now
    } else {
      let other = changes.pages.compactMap { id -> (Int, PageFace)? in
        guard let index = packet.index(of: id), case let face = PageFace(packet.pages[index]), face != faces[index]
        else { return nil }
        return (index, face)
      }
      guard !other.isEmpty else { return false }
      var now = faces
      for (index, face) in other { now[index] = face }
      faces = now
    }
    keptWidth = nil
    return true
  }

  /// Nothing may stay selected that isn't there any more.
  ///
  /// - Parameter before: The pages as they were, if any have come or gone.
  private func dropWhatIsGone(from before: [Page.ID]? = nil) {
    if !selectedMarks.isEmpty {
      let pages = Set(selectedMarks.compactMap { packet.index(ofPageWith: $0) })
      let left = pages.reduce(into: Set<Mark.ID>()) { left, index in
        for mark in packet.pages[index].marks where selectedMarks.contains(mark.id) { left.insert(mark.id) }
      }
      if left != selectedMarks { selectedMarks = left }
    }
    guard let before else { return }
    func isThere(_ page: Page.ID) -> Bool { packet.index(of: page) != nil }
    if let place = activeBlank, !isThere(place.page) { activeBlank = nil }
    if let typed = typing, !isThere(typed.page) { typing = nil }
    if !selectedPages.allSatisfy(isThere) { selectedPages = selectedPages.filter(isThere) }
    /// The one that takes its place: the page after it, or else the one before it.
    func next(to page: Page.ID) -> Page.ID? {
      let place = before.firstIndex(of: page) ?? 0
      return before[place...].first(where: isThere) ?? before[..<place].last(where: isThere)
        ?? packet.pages.first?.id
    }
    if let page = currentPage, !isThere(page) { currentPage = next(to: page) }
    if let page = gridHand.page, !gridPages.contains(where: { $0.id == page }) { gridHand.page = next(to: page) }
  }

  public func undo() { goThere(isBack: true) }
  public func redo() { goThere(isBack: false) }

  /// Takes a step back or forward, and shows where that was.
  private func goThere(isBack: Bool) {
    // Half of what is done at once is no step.
    if isWalking { hurry() } else { finishLargeStep() }
    typingPace.rest()
    let page = isBack ? packet.undoPage : packet.redoPage
    let wasThere = page.map { packet.index(of: $0) != nil } ?? false
    let chosen = chosen(isBack: isBack)
    let known = goingThrough == nil ? nil : page.flatMap { self.known[$0] }
    change(many: isBack ? packet.undoSize : packet.redoSize, moves: true) {
      isBack ? $0.undo() : $0.redo()
    } then: { [weak self] change in
      if let chosen { self?.follow(chosen, isBack: isBack) }
      self?.went(change ?? nil, isBack: isBack, pageWasThere: wasThere, known)
    }
  }

  /// - Parameters:
  ///   - pageWasThere: Whether the page it was about was among the others before.
  ///   - before: What was known of that page, for somebody who goes through the blanks.
  private func went(_ change: Packet.Change?, isBack: Bool, pageWasThere: Bool, _ before: PageFacts?) {
    if let aside = change?.aside {
      blankStep(aside, isBack: isBack)
      revertStep(aside, isBack: isBack)
    }
    leftReadable.step(isBack: isBack, in: packet)
    if isBack { endUndoneRewriting() }
    desk?.typedTextChanged()
    if let change, returnThrough(to: change.page, before: before, aside: change.aside) { return }
    guard let change, let page = change.page else { return }
    // Something about all of a page, which was there and can be seen: that is where they are looking.
    if change.area == nil, pageWasThere, desk?.sees(page) == true { return }
    look(at: page, change.area)
  }

  /// Brings a place on a page into view if it isn't, or else where the page begins.
  func look(at id: Page.ID, _ area: CGRect? = nil) {
    guard let size = page(id)?.size else { return }
    let top = min(size.height, 90)
    let beginning = CGRect(x: 0, y: size.height - top, width: size.width, height: top)
    desk?.reveal(id, area ?? beginning, isGentle: true)
  }

  // MARK: Tools

  /// - Parameter opensPad: Whether Sign asks for a signature if there is none.
  public func choose(_ tool: HandTool?, opensPad: Bool = true) {
    endCropping()
    endHiding()
    takeLabels()
    take(tool)
    guard tool == .sign else { return }
    // A signature has to exist before it can be put anywhere.
    if opensPad, person.signatures.isEmpty { sheet = .signature(nil) }
  }

  private func take(_ tool: HandTool?) {
    if tool != nil { leaveGrid() }
    endTyping()
    hasGoneThrough = false
    if self.tool != .sign { takenSignature = nil }
    self.tool = tool
    if tool == .fill || tool == .sign { askForBlanks() }
    putAwayCarried()
    if tool != nil { selectedMarks = [] }
    switch tool {
    // Words that are selected wait for the highlighter, which may only be chosen next.
    case .draw: if inHand.draw.shape == .highlighter { useOnSelectedWords() }
    case .blackOut, .editText: useOnSelectedWords()
    case .text, .fill, .sign, .note: wordSelection = nil
    case nil: break
    }
    // The margin opens now, and not later under the hand.
    if tool == .note { marginRule.ask() }
    desk?.handChanged()
  }

  /// The highlighter, Black out and Edit text take the words that were selected before they were picked up. But
  /// only if one can see which: those may have been found on another page long ago.
  func useOnSelectedWords() {
    if desk?.seesSelectedWords == false { wordSelection = nil }
    switch tool {
    case .blackOut: blackOutSelectedWords()
    case .editText: editSelectedWords()
    default: highlightSelectedWords()
    }
  }

  /// Whether there is something that a click beside it lets go of.
  var hasSelection: Bool { !selectedMarks.isEmpty || hasSelectedWords }

  public func select(_ mark: Mark.ID?) {
    if mark != nil { endTyping() }
    let marks: Set<Mark.ID> = mark.map { [$0] } ?? []
    guard selectedMarks != marks || wordSelection != nil else { return }
    selectedMarks = marks
    wordSelection = nil
    desk?.handChanged()
  }

  /// What was selected, as it was before a drag that was broken off.
  func select(again marks: Set<Mark.ID>, _ words: WordSelection?) {
    guard selectedMarks != marks || wordSelection != words else { return }
    (selectedMarks, wordSelection) = (marks, words)
    dropWhatIsGone()
    desk?.handChanged()
  }

  /// The keyboard has gone to the pages at the left.
  func letGoOnPaper() {
    guard !selectedMarks.isEmpty || wordSelection != nil else { return }
    letGo()
    desk?.handChanged()
  }

  /// Lets go of whatever is selected, for something else that begins.
  func letGo() {
    selectedMarks = []
    wordSelection = nil
  }

  // MARK: Saying something

  /// The id of whatever says that a change couldn't be made.
  private static let changing = "changing"
  /// And of whatever says that there is no copy, or that it didn't arrive.
  static let noCopy = "copy"

  /// The document is shown in a window, or in none any more.
  func speak(in messages: Messages) {
    for notice in self.messages.all.reversed() where notice.isOfDocument { messages.say(notice) }
    // What waits here is nothing to the document that comes into this window next.
    self.messages.waiting = nil
    self.messages = messages
    letOfferWait()
  }

  /// What is seen now, if it is about the document.
  var message: MarginMessage? {
    messages.shown.flatMap { $0.isOfDocument && $0.id != Self.earlierWork ? $0.message : nil }
  }

  func show(_ error: any Error) {
    guard !(error is CancellationError) else { return }
    say(error.localizedDescription, kind: .problem, id: Self.changing)
  }

  /// - Parameters:
  ///   - id: What it is about. There is only one about the same thing, and `unsay` takes it away when its reason is gone.
  ///   - isDanger: A copy or saved work isn't what somebody takes it for.
  func say(
    _ title: String, _ detail: String? = nil, kind: MarginMessage.Kind = .notice,
    id: String = UUID().uuidString, button: String? = nil, isDanger: Bool = false, action: @escaping () -> Void = {}
  ) {
    show(Notice(Words.Saying(title, detail), kind, id: id, button: button, isDanger: isDanger) { _ in action() })
  }

  func show(_ notice: Notice) {
    var notice = notice
    notice.isOfDocument = true
    messages.say(notice)
  }

  func unsay(_ id: String) { messages.unsay(id) }
  func isSaid(_ id: String) -> Bool { messages.isSaid(id) }

  /// Says the same in other words. Returns false if it isn't said any more.
  func resay(_ id: String, _ title: String, _ detail: String?, button: String?) -> Bool {
    messages.resay(id, title, detail, button: button)
  }

  private static let earlierWork = "question"

  private func sayQuestion() {
    guard let question else { return unsay(Self.earlierWork) }
    var notice = Notice(question.message()) { [weak self] in self?.endQuestion($0) }
    notice.onClose = { [weak self] in self?.endQuestion(nil) }
    notice.isDanger = true
    show(notice)
  }

  // MARK: Closing

  /// Stops everything in the background. The document is about to close.
  public func close() async {
    engines.keeper.remove(self)
    // It is kept with the rest.
    finishLargeStep()
    reading?.cancel()
    finding?.cancel()
    texts.stop()
    straightening?.cancel()
    hidingKind?.cancel()
    splitting?.cancel()
    comparing?.cancel()
    sending?.cancel()
    offerLook?.cancel()
    // Nothing comes of that any more, and a copy may be waiting for it.
    (offerLook, offerPressed) = (nil, nil)
    recognising?.cancel()
    endTyping()
    takeLabels()
    isClosed = true
    sheet = nil
    await finishCover?()
    // Beginning anew and then doing nothing leaves nothing behind.
    let empty = isFresh && !hasWork ? saver.document : nil
    // Whoever closes it although something isn't safe was asked before.
    do { try await saver.close() } catch { await saver.giveUp() }
    if let empty { try? await engines.keeper.work.forget([empty]) }
    // Whoever is just taking a copy may still be reading it.
    outbox.empty(after: Outbox.patience)
  }
}

/// What shows the document. The model only knows this much about it.
@MainActor
public protocol DeskShowing: AnyObject {
  /// The pages or the marks on them are different now.
  func documentChanged(_ changes: PageChanges, moves: Bool)
  /// Another tool, selection or blank.
  func handChanged()
  /// The text being typed was changed by something else than typing.
  func typedTextChanged()
  /// Whether any of the words that are selected can be seen.
  var seesSelectedWords: Bool { get }
  /// Whether a page can be seen where the paper comes to rest, and not only its edge.
  func sees(_ page: Page.ID) -> Bool
  /// Whether somebody can see what lies at a place on a page, now and where the paper comes to rest.
  func sees(_ page: Page.ID, _ area: CGRect) -> Bool
  /// Brings a place into view, if it isn't.
  func reveal(_ page: Page.ID, _ area: CGRect?, isGentle: Bool)
  /// The same with room for its note in the margin beside it, under the head of the margin and over its foot.
  func revealWithNote(_ page: Page.ID, _ area: CGRect, _ note: NoteTarget)
  /// Scrolls back as far as it has to if a note lies under the head of the margin, although its place on the page is in view.
  func bringOut(_ note: NoteTarget, beside area: CGRect, on page: Page.ID)
  /// Whether a place lies above what can be seen, so that somebody who goes on from here has it behind them.
  func isAboveView(_ page: Page.ID, _ area: CGRect) -> Bool
  /// Whether the paper is still on its way somewhere.
  var isMoving: Bool { get }
  /// A walk from blank to blank begins: remembers where the paper is and how large, and works out the one size of the walk.
  func beginComingClose(to stops: [CloseStop])
  /// Comes close to a blank, with room for its note beside it under the head of the margin.
  func comeClose(to stop: CloseStop, note: NoteTarget?, noteHeight: CGFloat?)
  /// The walk ends, and the paper goes back.
  func endComingClose(_ end: CloseEnd)
  /// Whether the person scrolled or chose a size during the walk. The stops leave the size alone then.
  var closeIsTheirs: Bool { get }
  /// Writes something out on a page, from its beginning to its end. It is gone again afterwards, and has to be put there.
  /// Goes close, from one place to the next, and back again at the end.
  func beginCloseUp(of places: [(page: Page.ID, area: CGRect)])
  func fly(to page: Page.ID, _ area: CGRect, pace: Double) -> Double
  func closeUpWrote()
  func endCloseUp(isGentle: Bool)
  func write(_ mark: Mark, on page: Page.ID, for duration: Double) async
  /// The keys go to the paper from now on, or to the text that is being typed there.
  func takeKeyboard()
  /// The same, if they are still in the field of a note in the margin.
  func takeKeyboardFromMargin()
  /// The place on a page beside a place in the margin, measured from the top of the first page.
  func place(besideMargin y: CGFloat) -> (page: Page.ID, height: CGFloat)?
  /// Puts words into the text that is being typed, where the caret is.
  func insert(_ text: String)
  /// Says something to VoiceOver that nothing on the screen says by itself.
  func announce(_ words: String)
}

/// Which page it is, and what it shows before anything is marked on it.
public struct PageFace: Equatable, Sendable {
  public let id: Page.ID
  public let size: CGSize
  let look: Page.Look

  init(_ page: Page) { (id, size, look) = (page.id, page.size, page.look) }
}

/// A blank on a page.
public struct BlankPlace: Hashable, Sendable {
  public var page: Page.ID
  public var blank: FormBlank.ID

  public init(page: Page.ID, blank: FormBlank.ID) {
    self.page = page
    self.blank = blank
  }
}

/// What the words being typed belong to.
public struct Typing: Equatable, Sendable {
  public enum Target: Equatable, Sendable {
    case text
    case blank(BlankPlace)
  }

  public var target: Target
  public var page: Page.ID
  /// The mark that holds the words. It isn't on the page while there are none.
  public var mark: Mark.ID
  /// It was begun just now, and isn't a text that was there.
  var isNew = false
}

/// One of our own sheets, over the document.
public enum DocumentSheet: Equatable {
  case lastLook(LookState)
  /// For a place to sign, or only to have a signature.
  case signature(SignPlace?)
  /// Asks who signs a line, if something speaks against the signature in use.
  case whoSigns(WhoSigns)
  case forget
  case goToPage
  /// Asks before the document goes back to its original.
  case revert
}

public enum SignPlace: Equatable, Sendable {
  case blank(BlankPlace)
  case point(CGPoint, page: Page.ID)
}

/// A document that has been read and is ready to be shown.
public struct OpenedDocument: Sendable {
  let file: ReadFile
  let found: FoundWork
  /// Why earlier work can't be shown.
  var problem: (any Error)?
  /// What the words under black areas are, worked out ahead.
  var heldNames: [String: String] = [:]
  /// Whether somebody is asked before earlier work is shown, also if it is only found later.
  var asks = false
  /// Somebody chose to begin anew, beside the work that there is.
  var isFresh = false
}
