import CoreGraphics
import Foundation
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
  public internal(set) var options = ToolOptions()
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

  /// What is said about the document, the newest last. Whatever waits for an answer or went wrong is
  /// seen again once the newer one is gone.
  private var said: [Said] = []
  /// Whether earlier work belongs to this document, which only the person can say.
  public internal(set) var question: WorkQuestion?
  /// The works it is about, until someone has answered. Closing the question isn't an answer.
  @ObservationIgnored var unanswered: [DocumentID] = []
  public internal(set) var sheet: DocumentSheet? {
    didSet {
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
  /// Why the copy on the slip couldn't leave.
  public internal(set) var lookProblem: Words.Saying?
  public internal(set) var sentAt: Date?

  /// Keeps all of this, and says how much of it is safe.
  public let saver: Saver
  /// The document as it was opened, with nothing done to it.
  @ObservationIgnored let file: ReadFile
  /// What its own pages come from, as the work that is kept calls it.
  @ObservationIgnored var origin: ContentDigest
  /// Something was done before it was opened this time.
  @ObservationIgnored var hadWork = false
  /// The work that all of this was brought from.
  @ObservationIgnored var continued: DocumentID?
  /// When something was last done.
  @ObservationIgnored var changedAt: Date?
  /// What each page of the PDF says, as soon as it was read.
  @ObservationIgnored var likenesses: [PageLikeness?] = []
  @ObservationIgnored var recognising: Task<Void, Never>?
  /// How much other work goes with this one if it is forgotten.
  var otherWork = 0
  /// There is ink on the signature pad that nobody has kept yet.
  var hasInk = false
  /// Whether a file is open in any window, or was added to what is open there.
  @ObservationIgnored var isOpenSomewhere: (URL) -> Bool = { _ in false }
  /// Another window may have the document that was asked for. Returns false if none has.
  @ObservationIgnored var onOpenElsewhere: (DocumentID) -> Bool = { _ in false }
  @ObservationIgnored let engines: Engines
  @ObservationIgnored let person: Person
  @ObservationIgnored let texts: PageTexts
  /// Draws what the model says. It is told at once, so that nothing it shows is a frame late.
  @ObservationIgnored public weak var desk: (any DeskShowing)?
  /// Those who wait until no sheet is open.
  @ObservationIgnored var afterSheet: [CheckedContinuation<Void, Never>] = []
  @ObservationIgnored private(set) var isClosed = false
  @ObservationIgnored var readLooks: [Page.ID: Page.Look] = [:]
  @ObservationIgnored var reading: Task<Void, Never>?
  @ObservationIgnored var finding: Task<Void, Never>?
  @ObservationIgnored var sending: Task<Void, Never>?
  @ObservationIgnored var checked: CheckedCopy?
  /// Where the same as something blacked out is written, as the person was told, and how the page
  /// looked then.
  @ObservationIgnored var toldPlaces: [(place: MarginCore.LastLook.Place, look: Page.Look)] = []
  /// What the message is about that offers to cover the same elsewhere.
  @ObservationIgnored var offer: SameElsewhere?
  /// Nil if all pages go.
  @ObservationIgnored var sendingOnly: [Page.ID]?
  /// Shows the print panel.
  @ObservationIgnored var onPrint: (CheckedCopy) -> Void = { _ in }
  @ObservationIgnored var heldNames: [String: String] = [:]
  /// What was held back since the document was opened, the last one at the end.
  @ObservationIgnored var heldInOrder: [HeldItem.ID] = []
  @ObservationIgnored var heldBefore: [HeldItem.ID] = []
  @ObservationIgnored var typingPace = TypingPace()
  /// Where new text will begin. It isn't a mark before something was typed.
  @ObservationIgnored public var textStart = TextStart()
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
    let sent = sentAt == nil ? nil : packet.pages
    var problem: (any Error)?
    do { try work(&packet) } catch { problem = error }
    // What was sent is no longer what is here.
    if let sent, !packet.pages.showTheSame(as: sent) { sentAt = nil }
    // What couldn't be done is of no interest any more once something else was. Nor is a copy that
    // failed: the next one is of other pages.
    if let problem { show(problem) } else { [Self.changing, Self.noCopy].forEach(unsay) }
    // A part may have been done. The desk shows the packet, whatever is in it now.
    settle(moves: moves)
    return problem == nil
  }

  private func settle(moves: Bool) {
    showChange(moves: moves)
    keepSoon()
  }

  func showChange(moves: Bool) {
    let now = packet.pages.map(PageFace.init)
    let before = faces
    let isOtherPages = now != before
    if isOtherPages {
      faces = now
      // What was selected may lie somewhere else now, or say something else.
      wordSelection = nil
    }
    dropWhatIsGone(from: before.map(\.id))
    followHeldBack()
    updateOffer()
    desk?.documentChanged(moves: moves)
    if isOtherPages {
      readNewPages()
      readTitles()
      lookAgain()
    }
  }

  /// Nothing may stay selected that isn't there any more.
  private func dropWhatIsGone(from before: [Page.ID]) {
    let pages = Set(faces.map(\.id))
    if selectedMarks.contains(where: { packet.page(with: $0) == nil }) {
      selectedMarks = selectedMarks.filter { packet.page(with: $0) != nil }
    }
    if let place = activeBlank, !pages.contains(place.page) { activeBlank = nil }
    if let typed = typing, !pages.contains(typed.page) { typing = nil }
    if !selectedPages.isSubset(of: pages) { selectedPages.formIntersection(pages) }
    if let page = currentPage, !pages.contains(page) {
      // The one that takes its place: the page after it, or else the one before it.
      let place = before.firstIndex(of: page) ?? 0
      currentPage =
        before[place...].first(where: pages.contains) ?? before[..<place].last(where: pages.contains)
        ?? packet.pages.first?.id
    }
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
    if let change, let page = change.page { look(at: page, change.area) }
  }

  /// Brings a place on a page into view if it isn't, or else where the page begins.
  func look(at id: Page.ID, _ area: CGRect? = nil) {
    guard let size = page(id)?.size else { return }
    let top = min(size.height, 90)
    let beginning = CGRect(x: 0, y: size.height - top, width: size.width, height: top)
    desk?.reveal(id, area ?? beginning, isGentle: true)
  }

  // MARK: Tools

  public func choose(_ tool: TrayTool?) {
    endTyping()
    self.tool = tool
    if tool != nil { selectedMarks = [] }
    if tool == .draw {
      // Words that are selected wait for the highlighter, which may only be chosen next.
      if options.draw.shape == .highlighter { highlightSelectedWords() }
    } else if tool != nil {
      wordSelection = nil
    }
    desk?.handChanged()
    // A signature has to exist before it can be put anywhere.
    if tool == .sign, person.signatures.isEmpty { sheet = .signature(nil) }
  }

  public func select(_ mark: Mark.ID?) {
    let marks: Set<Mark.ID> = mark.map { [$0] } ?? []
    guard selectedMarks != marks || wordSelection != nil else { return }
    selectedMarks = marks
    wordSelection = nil
    if let mark { takeStyle(of: mark) }
    desk?.handChanged()
  }

  /// Lets go of whatever is selected, for something else that begins.
  func letGo() {
    selectedMarks = []
    wordSelection = nil
  }

  // MARK: Saying something

  private struct Said {
    var message: MarginMessage
    var onAnswer: (MarginMessage.Answer) -> Void
  }

  /// The id of whatever says that a change couldn't be made.
  private static let changing = "changing"
  /// And of whatever says that there is no copy, or that it didn't arrive.
  static let noCopy = "copy"

  /// What is seen now.
  public internal(set) var message: MarginMessage? {
    get { said.last?.message }
    set {
      guard let newValue else { return _ = said.popLast() }
      if said.last?.message.id == newValue.id {
        said[said.count - 1].message = newValue
      } else {
        show(Notice(newValue))
      }
    }
  }

  func show(_ error: any Error) {
    guard !(error is CancellationError) else { return }
    say(error.localizedDescription, kind: .problem, id: Self.changing)
  }

  /// - Parameter id: What it is about. There is only one about the same thing, and `unsay` takes it
  ///   away when its reason is gone.
  func say(
    _ title: String, _ detail: String? = nil, kind: MarginMessage.Kind = .notice,
    id: String = UUID().uuidString, button: String? = nil, action: @escaping () -> Void = {}
  ) {
    show(Notice(Words.Saying(title, detail), kind, id: id, button: button) { _ in action() })
  }

  func show(_ notice: Notice) {
    // What only said that something happened isn't said again later.
    said.removeAll { $0.message.id == notice.message.id || $0.message.isPassing }
    said.append(Said(message: notice.message, onAnswer: notice.onAnswer))
  }

  func unsay(_ id: String) { said.removeAll { $0.message.id == id } }

  /// Says the same in other words. Returns false if it isn't said any more.
  func resay(_ id: String, _ title: String, _ detail: String?, button: String?) -> Bool {
    guard let index = said.firstIndex(where: { $0.message.id == id }) else { return false }
    var message = said[index].message
    (message.title, message.detail, message.action) = (title, detail, button)
    said[index].message = message
    return true
  }

  func answerMessage() { endMessage(.action) }

  /// The message was closed, or one of its buttons was pressed.
  func endMessage(_ answer: MarginMessage.Answer?) {
    guard let ended = said.popLast(), let answer else { return }
    ended.onAnswer(answer)
  }

  /// Stops everything in the background. The document is about to close.
  public func close() async {
    engines.keeper.remove(self)
    reading?.cancel()
    finding?.cancel()
    sending?.cancel()
    recognising?.cancel()
    endTyping()
    isClosed = true
    sheet = nil
    await finishCover?()
    // Whoever closes it although something isn't safe was asked before.
    do { try await saver.close() } catch { await saver.giveUp() }
    // Whoever is just taking a copy may still be reading it.
    outbox.empty(after: Outbox.patience)
  }
}

extension MarginMessage {
  /// It only says that something happened. Nobody has to do anything about it.
  var isPassing: Bool { kind == .notice && action == nil }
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
  /// Brings a place into view, if it isn't.
  func reveal(_ page: Page.ID, _ area: CGRect?, isGentle: Bool)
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
