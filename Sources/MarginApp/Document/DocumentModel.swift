import AppKit
import MarginCore
import MarginUI
import Observation
import PrivateStore

/// A document being worked on: the one place that says what is so.
///
/// The desk, the margin, the pages at the left, the tray and the menus all show this and ask it for
/// changes. None of them keeps anything of its own that could disagree with it.
@MainActor
@Observable
public final class DocumentModel {
  public let name: String
  public var url: URL { file.url }
  public internal(set) var packet: Packet
  /// The pages without what is on them. It changes far less often than `packet`, so whoever only
  /// shows which pages there are isn't disturbed by every stroke.
  public private(set) var faces: [PageFace] = []

  // MARK: In hand

  public internal(set) var tool: TrayTool?
  /// What the tools draw, write and cover with. `options` is what the strip above the tray shows.
  public internal(set) var inHand = ToolOptions()
  /// The ink of the highlighter while something else is drawn with, and the other way round.
  @ObservationIgnored var otherInk = DrawOptions(shape: .highlighter, colour: .yellow)
  public internal(set) var selectedMarks: Set<Mark.ID> = []
  /// Words on the pages themselves. Either they are selected or marks are.
  public internal(set) var wordSelection: WordSelection?
  public internal(set) var selectedPages: Set<Page.ID> = []
  /// The page in the middle of the window.
  public internal(set) var currentPage: Page.ID?
  /// The blank being filled in, or a line about to be signed.
  public internal(set) var activeBlank: BlankPlace?
  /// The text being typed on a page.
  public internal(set) var typing: Typing?
  /// The note the pointer is on.
  public internal(set) var pointedNote: NoteTarget?

  // MARK: Read from the pages

  public internal(set) var blanks: [Page.ID: [FormBlank]] = [:]
  public internal(set) var blankChanges = WorkState.Blanks()
  public internal(set) var find = FindState() { didSet { findChanged(from: oldValue) } }
  public internal(set) var foundPlaces: [FoundPlace] = []
  /// The first line on pages that are held back.
  public internal(set) var pageTitles: [Page.ID: String] = [:]

  // MARK: Said to the person

  public internal(set) var message: MarginMessage?
  /// Whether earlier work belongs to this document, which only the person can say.
  public internal(set) var question: WorkQuestion?
  public internal(set) var sheet: DocumentSheet?
  /// Whether the copy is meant to be sent or saved.
  public internal(set) var aim = LastLook.Aim.send
  public internal(set) var sentAt: Date?

  /// Keeps all of this, and says how much of it is safe.
  public let saver: Saver
  /// The document as it was opened, with nothing done to it.
  @ObservationIgnored let file: ReadFile
  /// What its own pages come from, as the work that is kept calls it.
  @ObservationIgnored var origin: ContentDigest
  /// Something was done before it was opened this time.
  @ObservationIgnored var hadWork = false
  /// Earlier work on another version of the PDF, if all of it was brought along.
  @ObservationIgnored var continued: DocumentID?
  /// Another window may have the document that was asked for. Returns false if none has.
  @ObservationIgnored var onOpenElsewhere: (DocumentID) -> Bool = { _ in false }
  @ObservationIgnored let engines: Engines
  @ObservationIgnored let person: Person
  @ObservationIgnored let texts: PageTexts
  /// Draws what the model says. It is told at once, so that nothing it shows is a frame late.
  @ObservationIgnored public weak var desk: (any DeskShowing)?
  @ObservationIgnored var messageAction: (MarginMessage.Answer) -> Void = { _ in }
  @ObservationIgnored var readLooks: [Page.ID: Page.Look] = [:]
  @ObservationIgnored var reading: Task<Void, Never>?
  @ObservationIgnored var finding: Task<Void, Never>?
  /// What was found in print. `foundPlaces` also has what was written on the pages.
  @ObservationIgnored var foundPrinted = FoundWords()
  /// Where to begin to look, until the person goes somewhere else.
  @ObservationIgnored var findStart: Page.ID?
  /// The message that says which pages can't be searched.
  @ObservationIgnored var pictureHint: MarginMessage.ID?
  @ObservationIgnored var sending: Task<Void, Never>?
  @ObservationIgnored var checked: CheckedCopy?
  /// Where the same as something blacked out is written, as the person was told, and how the page
  /// looked then.
  @ObservationIgnored var toldPlaces: [(place: MarginCore.LastLook.Place, look: Page.Look)] = []
  /// The message that offers to cover the same elsewhere.
  @ObservationIgnored var offer: SameElsewhere?
  /// Black areas that lie on words nobody has read yet.
  @ObservationIgnored var unread: [Mark.ID: Packet.Gesture] = [:]
  /// The last press on a tool in the tray.
  @ObservationIgnored private var pressed: (tool: TrayTool, at: ContinuousClock.Instant)?
  /// The message that says how to sign.
  @ObservationIgnored var signingHint: MarginMessage.ID?
  /// Nil if all pages go.
  @ObservationIgnored var sendingOnly: [Page.ID]?
  /// Shows the print panel.
  @ObservationIgnored var onPrint: (CheckedCopy) -> Void = { _ in }
  @ObservationIgnored var heldNames: [String: String] = [:]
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
    use(document.found)
    faces = packet.pages.map(PageFace.init)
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
    do {
      try work(&packet)
    } catch {
      show(error)
      // A part may have been done. The desk shows the packet, whatever is in it now.
      settle(moves: moves)
      return false
    }
    settle(moves: moves)
    return true
  }

  private func settle(moves: Bool) {
    showChange(moves: moves)
    keepSoon()
  }

  func showChange(moves: Bool) {
    let now = packet.pages.map(PageFace.init)
    let isOtherPages = now != faces
    if isOtherPages {
      faces = now
      // What was selected may lie somewhere else now, or say something else.
      wordSelection = nil
    }
    dropWhatIsGone()
    if let typedMark { draft = typedMark }
    updateOffer()
    followFound(isOtherPages: isOtherPages)
    desk?.documentChanged(moves: moves)
    if isOtherPages {
      readNewPages()
      readTitles()
    }
  }

  /// Nothing may stay selected that isn't there any more.
  private func dropWhatIsGone() {
    let pages = Set(faces.map(\.id))
    if selectedMarks.contains(where: { packet.page(with: $0) == nil }) {
      selectedMarks = selectedMarks.filter { packet.page(with: $0) != nil }
    }
    if let place = activeBlank, !pages.contains(place.page) { activeBlank = nil }
    if let typed = typing, !pages.contains(typed.page) { typing = nil }
    if !selectedPages.isSubset(of: pages) { selectedPages.formIntersection(pages) }
    if let page = currentPage, !pages.contains(page) { currentPage = packet.pages.first?.id }
  }

  public func undo() { goTo(stepping { $0.undo() }) }
  public func redo() { goTo(stepping { $0.redo() }) }

  private func stepping(_ step: (inout Packet) -> Packet.Change?) -> Packet.Change? {
    typingPace.rest()
    var change: Packet.Change?
    self.change(moves: true) { change = step(&$0) }
    return change
  }

  private func goTo(_ change: Packet.Change?) {
    desk?.typedTextChanged()
    guard let change, let page = change.page else { return }
    desk?.reveal(page, change.area, isGentle: true)
  }

  // MARK: Tools

  public func choose(_ tool: TrayTool?) {
    take(tool)
    guard tool == .sign else { return }
    // A signature has to exist before it can be put anywhere.
    if person.signatures.isEmpty { sheet = .signature(nil) } else { sayHowToSign() }
  }

  /// A tool in the tray was pressed. The one in hand is put down, but not by the second press of a
  /// double click.
  func press(_ tool: TrayTool) {
    let now = ContinuousClock.now
    let before = pressed
    pressed = (tool, now)
    if tool == self.tool, let before, before.tool == tool,
      now - before.at < .seconds(NSEvent.doubleClickInterval)
    {
      return
    }
    choose(tool == self.tool ? nil : tool)
  }

  /// A letter picks up its tool, unless it may be meant for something else. Returns false if it does
  /// nothing.
  func choose(letter: Character) -> Bool {
    guard let tool = TrayTool(key: letter), typing == nil, activeBlank == nil, !hasSelection
    else { return false }
    take(tool)
    if tool == .sign { sayHowToSign() }
    return true
  }

  private func take(_ tool: TrayTool?) {
    endTyping()
    self.tool = tool
    if tool != nil { selectedMarks = [] }
    switch tool {
    // Words that are selected wait for the highlighter, which may only be chosen next.
    case .draw: if inHand.draw.shape == .highlighter { useOnSelectedWords() }
    case .blackOut: useOnSelectedWords()
    case .text, .fill, .sign: wordSelection = nil
    case nil: break
    }
    if tool != .sign { unsayHowToSign() }
    desk?.handChanged()
  }

  /// The highlighter and Black out take the words that were selected before they were picked up. But
  /// only if one can see which: those may have been found on another page long ago.
  func useOnSelectedWords() {
    if desk?.seesSelectedWords == false { wordSelection = nil }
    if tool == .blackOut { blackOutSelectedWords() } else { highlightSelectedWords() }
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

  /// Lets go of whatever is selected, for something else that begins.
  func letGo() {
    selectedMarks = []
    wordSelection = nil
  }

  // MARK: Saying something

  func show(_ error: any Error) {
    guard !(error is CancellationError) else { return }
    say(error.localizedDescription, kind: .problem)
  }

  func say(
    _ title: String, _ detail: String? = nil, kind: MarginMessage.Kind = .notice,
    button: String? = nil, action: (() -> Void)? = nil
  ) {
    messageAction = { _ in action?() }
    message = MarginMessage(kind: kind, title: title, detail: detail, action: button)
  }

  /// Says something in passing. What asks for something, or went wrong, stays instead.
  @discardableResult
  func mention(_ title: String, _ detail: String? = nil) -> MarginMessage.ID? {
    if let message, message.kind != .notice || message.action != nil { return nil }
    say(title, detail)
    return message?.id
  }

  func show(_ notice: Notice) {
    messageAction = notice.onAnswer
    message = notice.message
  }

  func answerMessage() { endMessage(.action) }

  /// The message was closed, or one of its buttons was pressed.
  func endMessage(_ answer: MarginMessage.Answer?) {
    let action = messageAction
    (message, messageAction) = (nil, { _ in })
    if let answer { action(answer) }
  }

  /// Stops everything in the background. The document is about to close.
  public func close() async {
    engines.keeper.remove(self)
    reading?.cancel()
    finding?.cancel()
    sending?.cancel()
    endTyping()
    await finishCover?()
    try? await saver.close()
    outbox.empty()
  }
}

/// What shows the document. The model only knows this much about it.
@MainActor
public protocol DeskShowing: AnyObject {
  /// The pages or the marks on them are different now.
  func documentChanged(moves: Bool)
  /// Another tool, selection or blank.
  func handChanged()
  /// The text being typed was changed by something else than typing.
  func typedTextChanged()
  /// Whether any of the words that are selected can be seen.
  var seesSelectedWords: Bool { get }
  /// Brings a place into view, if it isn't.
  func reveal(_ page: Page.ID, _ area: CGRect?, isGentle: Bool)
  /// The keys go to the paper from now on.
  func takeKeyboard()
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
  case forget
  case goToPage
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
}
