import AppKit
import MarginCore
import MarginUI
import PrivateStore
import SwiftUI
import UniformTypeIdentifiers

/// One window: empty at first, then with a document in it.
@MainActor
public final class DocumentWindowController: NSWindowController, NSWindowDelegate {
  package let engines: Engines
  let person: Person
  let state = WindowState()
  private lazy var root = WindowRoot(state)
  private(set) var stage: DocumentStage?
  private var bar: OverlayHost<BarPart>?
  private var toolbar: OverlayHost<ToolbarPart>?
  private(set) var sheets: OverlayHost<SheetPart>?
  private var cards: OverlayHost<CardPart>?
  private var empty: OverlayHost<EmptyPart>?
  /// Takes the empty layer of the card away, once it has been seen going.
  private var hidingCards: Task<Void, Never>?
  private var isFinding = false
  /// Where the keyboard was before a sheet or a field in the bar borrowed it.
  private weak var lender: NSView?
  /// The same before all pages were shown at a glance. A sheet may open over them.
  private weak var gridLender: NSView?
  private var hasGrid = false
  /// Copies that are being handed over. Each stays until it has arrived or was given up, which can take
  /// longer than the next one.
  var sharing: [SharePicker] = []
  /// The panel of the Mac that hangs on this window, until it is answered.
  var panel: NSSavePanel?
  /// What happens with the answer.
  var onAnswer: ((NSApplication.ModalResponse) -> Void)?
  var printing: Printing?
  /// Tools for developers take the copy here, so that no panel opens.
  package var onPrint: ((CheckedCopy, CopyName) -> Void)?
  /// The same for panels that ask for a file.
  package var onPanel: ((NSSavePanel) -> Void)?
  /// What is chosen in such a panel. It isn't asked itself: one that wasn't shown names the person's own folders.
  package var chosenPlace: URL?
  /// And for what is shown in Finder.
  package var onReveal: ((URL) -> Void)?
  /// And for the list of ways to send one, with the button it would open at.
  package var onShare: ((SharePicker, NSView) -> Void)?
  /// Tools for developers have one of their own, so that they never touch what someone copied.
  package var clipboard = NSPasteboard.general
  /// And a voice that makes no sound.
  package var voice: any Voice = SystemVoice.shared
  /// Those in the window for saving, while it is open. A password may be among them.
  var saveChoices: SaveChoices?
  private var opening: Task<Void, Never>?

  /// The window has closed.
  var onClose: (DocumentWindowController) -> Void = { _ in }
  /// Something changed that other windows show too.
  var onKept: () -> Void = {}
  /// Someone asked for another file, which may be open elsewhere.
  var onOpen: ([URL], DocumentWindowController) -> Void = { _, _ in }
  /// Several files are to be a new document.
  var onJoin: ([URL], DocumentWindowController) -> Void = { _, _ in }
  /// Someone showed where a document has gone.
  var onFound: (Document, URL, DocumentWindowController) -> Void = { _, _, _ in }
  /// The same for the made-up form.
  var onPractice: (DocumentWindowController) -> Void = { _ in }
  /// The same for one of the recent documents.
  var onOpenRecent: (String, DocumentWindowController) -> Void = { _, _ in }
  /// Work that was asked for here is open already. Brings its window to the front if it is one of
  /// this app's, and returns false if not.
  var onOpenElsewhere: (DocumentID) -> Bool = { _ in false }

  public var model: DocumentModel? { state.model }
  public var desk: DeskController? { stage?.desk }
  var onForget: (DocumentID) async throws -> Void = { _ in }
  /// Opens the settings at a part of them.
  var onSettings: (SettingsSection) -> Void = { _ in }
  /// Whether a file is open in any window, or was added to what is open there.
  var isOpenSomewhere: (URL) async -> Bool = { _ in false }
  /// Makes an empty window that can become a tab of this one.
  var onNewTab: () -> DocumentWindowController? = { nil }
  /// What the window shows or is about to show.
  private(set) var file: URL?
  /// Which one it is, as its disk said before it was read. Nil until then.
  private(set) var version: FileVersion?
  /// Looks whether another window shows the file that was asked for, once its disk says which one it is.
  private var asking: Task<DocumentWindowController?, Never>?
  /// The last file that couldn't be opened here, and why.
  private(set) var failure: (file: URL, why: any Error)?
  /// The work someone asked for, until it is open.
  private var wanted: WantedWork?
  /// Whether to ask before work on the file is shown that is being opened.
  private var asks = true
  /// The file that was read and the work on it, while somebody decides whether to go on with that.
  private var offered: (file: ReadFile, works: [OfferedWork])?
  /// It was made for one file, and has no use without it. Says what there is to say in another
  /// window and closes this one, or returns false if there is no other.
  var onGiveUp: ((DocumentWindowController, (DocumentWindowController) -> Notice?) -> Bool)?
  /// The window is about to close, and what was done in it is being saved.
  private var closing: Task<Void, Never>?

  public init(engines: Engines, person: Person) {
    self.engines = engines
    self.person = person
    let screen = NSScreen.main?.visibleFrame.size ?? Measure.openingWindow
    let window = DocumentWindow(
      size: CGSize(
        width: min(Measure.openingWindow.width, screen.width),
        height: min(Measure.openingWindow.height, screen.height)))
    super.init(window: window)
    window.delegate = self
    window.contentView = root
    build()
    window.title = "margin."
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("Windows are built in code.") }

  private func build() {
    let empty = OverlayHost(
      EmptyPart(
        state: state, onOpen: { [weak self] in self?.chooseFile() },
        onPractice: { [weak self] in
          if let self { self.onPractice(self) }
        },
        onOpenRecent: { [weak self] id in
          if let self { self.onOpenRecent(id, self) }
        },
        onDrop: { [weak self] providers in
          DroppedFiles.read(providers) { urls in
            guard let self, !urls.isEmpty else { return }
            self.onOpen(urls, self)
          }
        }, onCancel: { [weak self] in self?.cancelOpening() }), onEscape: { [weak self] in self?.escapeEmpty() })
    empty.takesAll = true
    let bar = OverlayHost(
      BarPart(
        state: state, desk: { [weak self] in self?.desk },
        onCommand: { [weak self] in
          guard let self else { return }
          NSApplication.shared.sendAction($0, to: self.window?.responds(to: $0) == true ? self.window : self, from: nil)
        },
        onStanding: { [weak self] in await self?.standingLinesNow() ?? [] },
        onView: { [weak self] in self?.switchCard(at: $0) },
        onTyped: { [weak self] in self?.giveKeyboardBack() }),
      onEscape: { [weak self] in self?.desk?.escape() })
    let toolbar = OverlayHost(ToolbarPart(state: state), onEscape: { [weak self] in self?.desk?.escape() })
    let sheets = OverlayHost(
      SheetPart(
        state: state, person: person, place: { [weak self] in self?.desk?.place },
        onPassword: { [weak self] url, password in self?.unlock(url, with: password) },
        onCancelOpening: { [weak self] in self?.cancelOpening() },
        onContinue: { [weak self] in self?.goOn(with: $0, always: $1) },
        onFresh: { [weak self] in self?.startFresh(always: $0) },
        onShare: { [weak self] in self?.shareCopy(at: $0) },
        onSave: { [weak self] in self?.save() },
        onSaveInFolder: { [weak self] in
          guard let self, !self.hasPanel else { return }
          self.model?.saveInFolder()
        },
        onFolder: { [weak self] in self?.saveInNewFolder() },
        onEachTime: { [weak self] in self?.saveEachTime() },
        onAskFolder: { [weak self] in self?.askForFolderAgain() },
        onPrint: { [weak self] in self?.model?.printAnyway() },
        onForget: { [weak self] in self?.forget() }))
    sheets.takesAll = true
    sheets.grip = root.grip
    let cards = OverlayHost(
      CardPart(
        state: state, content: { [weak self] in self?.card ?? CardContent(groups: []) },
        onChoose: { [weak self] in self?.take($0) }, onPoint: { [weak self] in self?.pointerLights($0) }),
      onEscape: { [state] in state.card = nil })
    cards.isHidden = true
    (self.empty, self.bar, self.toolbar, self.sheets, self.cards) = (empty, bar, toolbar, sheets, cards)
    root.set(content: empty, bar: bar, toolbar: toolbar, sheets: sheets, cards: cards)
    followCards()
    followSheets()
    followFind()
    followGrid()
    followSteps()
    followTextSize()
  }

  /// What Undo and Redo say in the bar is what the menu says at that moment.
  private func followSteps() {
    withObservationTracking {
      _ = (state.model?.packet, state.model?.sheet)
    } onChange: { [weak self] in
      DispatchQueue.main.async { MainActor.assumeIsolated { self?.followSteps() } }
    }
    showSteps()
  }

  /// Also asked after every key and press: what is typed in a field has steps of its own, and tells nobody.
  func showSteps() {
    func step(_ action: Selector, _ name: String) -> BarStep {
      let item = NSMenuItem(title: name, action: action, keyEquivalent: "")
      let isEnabled = (window as? DocumentWindow)?.canStep(item) == true
      return BarStep(item.title, isEnabled: isEnabled)
    }
    let undo = step(#selector(DocumentWindow.undo(_:)), Words.current.bar.undo)
    let redo = step(#selector(DocumentWindow.redo(_:)), Words.current.bar.redo)
    if state.undo != undo { state.undo = undo }
    if state.redo != redo { state.redo = redo }
  }

  /// Larger text can make the toolbar higher.
  private func followTextSize() {
    withObservationTracking {
      _ = state.textScale
    } onChange: { [weak self] in
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          self?.root.needsLayout = true
          self?.followTextSize()
        }
      }
    }
  }

  /// While none is open, nothing lies over the document.
  private func followCards() {
    let isOpen = withObservationTracking {
      state.card != nil
    } onChange: { [weak self] in
      DispatchQueue.main.async { MainActor.assumeIsolated { self?.followCards() } }
    }
    let wasOpen = cards?.takesAll == true
    cards?.takesAll = isOpen
    // Another one may have opened since, and it would be taken away while somebody reads it.
    hidingCards?.cancel()
    if isOpen {
      cards?.isHidden = false
      desk?.pointerLeft()
    } else {
      hidingCards = Task { [weak self] in
        // It is still seen going.
        try? await Task.sleep(for: .milliseconds(350))
        if !Task.isCancelled { self?.cards?.isHidden = true }
      }
      if wasOpen { findPointer() }
    }
  }

  /// What lay over the paper is gone. The pointer may rest there again, and not move for a while.
  private func findPointer() {
    guard let window = window as? DocumentWindow, window.isKeyWindow, let event = window.restingPointer else { return }
    desk?.pointerMoved(event)
  }

  // MARK: The keyboard

  /// The one way the keyboard goes to a sheet or to the bar.
  private func lendKeyboard(to view: NSView) {
    view.layoutSubtreeIfNeeded()
    // SwiftUI moves the keyboard only within a view that has it already.
    let target = view.firstField ?? view
    let first = window?.firstResponder as? NSView
    guard first?.isDescendant(of: target) != true else { return }
    if first?.isDescendant(of: view) != true {
      // Letters in a field are taken by a text view that is lent to it.
      lender = (first as? NSTextView)?.delegate as? NSTextField ?? first
    }
    window?.makeFirstResponder(target)
  }

  /// And the one way it comes back to where it was: the text being typed, the pages at the left, the
  /// find field, or else the paper. If the person has put it there already, it stays. While all pages lie over the
  /// document, it goes to them.
  private func giveKeyboardBack() {
    guard let window, !hasSheet else { return }
    defer { lender = nil }
    let hasGrid = model?.gridIsOpen == true
    if let stage, (window.firstResponder as? NSView)?.isDescendant(of: stage) == true, stage.isInGrid == hasGrid {
      return
    }
    let place = lender.flatMap { lender in
      lender.window === window
        && (lender is NSTextField || (hasGrid ? stage?.isGrid(lender) : stage?.isStrip(lender)) == true) ? lender : nil
    }
    window.makeFirstResponder(place ?? (hasGrid ? stage?.gridKeys : stage?.desk.keyboard) ?? window)
  }

  /// All pages at a glance have the keyboard as long as they are open, because nothing under them can be seen.
  private func followGrid() {
    let isOpen = withObservationTracking {
      state.model?.gridIsOpen == true
    } onChange: { [weak self] in
      DispatchQueue.main.async { MainActor.assumeIsolated { self?.followGrid() } }
    }
    guard isOpen != hasGrid else { return }
    hasGrid = isOpen
    stage?.gridIsOver(isOpen)
    if isOpen, let stage, !hasSheet {
      lendKeyboard(to: stage.gridKeys)
      (gridLender, lender) = (lender, nil)
    } else if !isOpen, stage?.isInGrid == true {
      lender = gridLender
      giveKeyboardBack()
    }
    findPointer()
    if NSWorkspace.shared.isVoiceOverEnabled, let stage {
      NSAccessibility.post(element: stage, notification: .layoutChanged)
    }
  }

  /// Typing goes to the find field when it opens, and back when it closes. While it is open, the
  /// keyboard stays wherever the person has put it.
  private func followFind() {
    let isOpen = withObservationTracking {
      state.model?.find.isOpen == true
    } onChange: { [weak self] in
      DispatchQueue.main.async { MainActor.assumeIsolated { self?.followFind() } }
    }
    guard isOpen != isFinding else { return }
    isFinding = isOpen
    if isOpen { state.card = nil }
    if isOpen { goToFindField() } else { giveKeyboardBack() }
  }

  func goToFindField() { if let bar { lendKeyboard(to: bar) } }

  /// Whether one of our sheets lies over the window, whatever it is about.
  var hasSheet: Bool { sheets?.takesAll == true }

  /// The views of a sheet lie over everything, so they are hidden while there is none.
  private func followSheets() {
    let hasSheet = withObservationTracking {
      state.isCovered
    } onChange: { [weak self] in
      DispatchQueue.main.async { MainActor.assumeIsolated { self?.followSheets() } }
    }
    guard let sheets else { return }
    if hasSheet {
      state.card = nil
      sheets.takesAll = true
      sheets.isHidden = false
      // Escape and Return are for the sheet now, and not for the page under it. Nor is the pointer.
      lendKeyboard(to: sheets)
      // The field for the password that was there before is still seen going, and would take the keyboard with it.
      if case .offering = state.phase { window?.makeFirstResponder(sheets) }
      desk?.pointerLeft()
    } else {
      // It still has to be seen going.
      sheets.takesAll = false
      giveKeyboardBack()
    }
  }

  /// Pages that are chosen in the strip are let go of by a click anywhere else in the window. Moving the
  /// window or the scroller isn't one.
  func pressed(_ part: NSView?) {
    guard let model, model.sheet == nil, let stage, let part = part as? any WindowPart,
      !(part is BarHandle), !stage.isStrip(part), !stage.isGrid(part)
    else { return }
    model.select(pages: [])
  }

  // MARK: Opening

  /// Whether a file can be opened here without putting another one away.
  var isFree: Bool { state.phase == .empty }

  /// Whether it is this file that the window shows, and not an older version of it or another one that lay in its place.
  /// It goes by the file itself rather than its name, so that a link or other capitals don't open it twice.
  ///
  /// No disk is asked here, because the window would stand still until it answers.
  ///
  /// - Parameter version: What the disk said about it just now.
  func shows(_ url: URL, _ version: FileVersion?) -> Bool {
    guard file != nil else { return false }
    guard let model else {
      return isOpening(url) || version.flatMap { self.version?.isSameFile(as: $0) } == true
    }
    guard let known = model.file.version else { return file?.path == url.path }
    return known == version
  }

  /// Whether the window is about to show this work.
  func isOpening(_ document: DocumentID) -> Bool { model == nil && wanted?.document.id == document }

  /// The same for a file, by its name alone.
  func isOpening(_ url: URL) -> Bool { model == nil && file?.path == url.path }

  /// - Parameter asks: Somebody may have worked on it before. False if it is clear that they want to go on.
  public func open(_ url: URL, asks: Bool = true) { open(url, asks: asks) { _ in nil } }

  /// - Parameter elsewhere: The window that shows this version of the file already. Then this one stays as it was.
  func open(_ url: URL, asks: Bool, unless elsewhere: @escaping (FileVersion) -> DocumentWindowController?) {
    (wanted, self.asks) = (nil, asks)
    read(url, unless: elsewhere)
  }

  /// The window that has shown the file already which was to be opened here. Waits until the disk has said so.
  func shownElsewhere() async -> DocumentWindowController? { await asking?.value }

  /// There is nothing to show here, because another window does.
  private struct IsShownElsewhere: Error {}

  /// Opens a document with the work that was done on it, also if its file was renamed or moved.
  func open(_ document: Document) {
    wanted = WantedWork(document: document)
    state.unsayOpening()
    state.phase = .opening(document.title)
    opening = Task { [weak self] in
      // Looking for it can wait for a disk that has gone to sleep.
      let url = (try? await DiskThreads.run { document.locate() }) ?? nil
      guard !Task.isCancelled, let self else { return }
      if let url { self.read(url) } else { await self.lookInTheStore(for: document) }
    }
  }

  /// Someone showed where a document has gone.
  func open(_ document: Document, at url: URL) {
    wanted = WantedWork(document: document, isShown: true)
    read(url)
  }

  /// What was dropped without a file has none on this Mac. It is kept with its work.
  private func lookInTheStore(for document: Document) async {
    let url = await engines.keeper.file(of: document)
    guard !Task.isCancelled else { return }
    if let url { open(document, at: url) } else { isMissing(document) }
  }

  private func read(
    _ url: URL, password: String? = nil,
    unless elsewhere: @escaping (FileVersion) -> DocumentWindowController? = { _ in nil }
  ) {
    if file != url { version = nil }
    (file, failure, offered) = (url, nil, nil)
    asking?.cancel()
    let question = Task { [weak self] () -> DocumentWindowController? in
      guard let version = await FileVersion.now(of: url), !Task.isCancelled, let self, isOpening(url) else {
        return nil
      }
      self.version = version
      return elsewhere(version)
    }
    asking = question
    state.unsayOpening()
    if password == nil { state.phase = .opening(url.title) }
    let asks = asks && wanted == nil && Settled.asksAboutWork
    openSoon(url) { [engines, wanted] in
      if await question.value != nil { throw IsShownElsewhere() }
      return try await OpenedDocument.open(url, password: password, wanted: wanted, asks: asks, engines: engines)
    }
  }

  private func openSoon(_ url: URL, _ open: @escaping @MainActor () async throws -> OpenedDocument) {
    opening = Task { [weak self] in
      do {
        let document = try await open()
        guard !Task.isCancelled, let self else { return }
        guard document.found.offer.isEmpty else { return await offer(document) }
        // First everything that lies round the pages, out of sight, and then the pages with all that is on them. Both in
        // one go would keep the window from answering for longer than somebody notices.
        let shown = prepare(document)
        try? await Task.sleep(for: .milliseconds(1))
        if Task.isCancelled { await discard(shown) } else { show(shown) }
      } catch {
        var isThere = true
        if self?.wanted != nil {
          // It was found a moment ago, so what was found may have been a name without a file.
          isThere = (try? await DiskThreads.run { FileManager.default.isReadableFile(atPath: url.path) }) ?? true
        }
        guard !Task.isCancelled else { return }
        self?.couldNotOpen(url, error, isGone: !isThere)
      }
    }
  }

  // MARK: Going on, or starting fresh

  /// Asks before anything of the earlier work is shown.
  private func offer(_ document: OpenedDocument) async {
    let works = document.found.offer
    // Under another name it may be open already, and then there is nothing to choose.
    if works.contains(where: { onOpenElsewhere($0.work.id) }) { return leaveEmpty() }
    let covers = await Self.pictures(works.map(\.work.glance?.cover))
    guard !Task.isCancelled else { return }
    offered = (document.file, works)
    showOffers(covers)
  }

  private static func pictures(_ covers: [Data?]) async -> [CGImage?] {
    await Task.detached(priority: .userInitiated) { covers.map { $0.flatMap(Recents.picture) } }.value
  }

  private func showOffers(_ covers: [CGImage?]) {
    guard let works = offered?.works else { return }
    let moments = works.map(\.work).moments()
    let offers = works.indices.map { index in
      let (work, tally) = (works[index].work, works[index].tally)
      let picture = covers[index].map {
        Image(nsImage: NSImage(cgImage: $0, size: CGSize(width: $0.width, height: $0.height)))
      }
      return WorkOffer(
        id: work.id.description, moment: moments[index], made: Words.current.again.made(Words.Made(tally)),
        image: picture, aspect: work.glance?.aspect ?? WorkGlance().aspect)
    }
    state.phase = .offering(offers, isOpening: false)
  }

  private func goOn(with id: String, always: Bool) {
    guard let offered, let work = offered.works.first(where: { $0.work.id.description == id })?.work else { return }
    if always { Settled.asksAboutWork = false }
    if case .offering(let offers, _) = state.phase { state.phase = .offering(offers, isOpening: true) }
    openSoon(offered.file.url) { [engines] in
      try await OpenedDocument.open(
        offered.file, wanted: WantedWork(document: work.document, isShown: true), engines: engines)
    }
  }

  /// The PDF as it is on the disk. The earlier work stays, and is found again in the menu under *Saved*.
  private func startFresh(always: Bool) {
    guard let offered else { return }
    if always { Settled.asksAboutWork = false }
    show(OpenedDocument(file: offered.file, found: FoundWork(), isFresh: true))
  }

  /// Some of what is offered was forgotten elsewhere. Without any there is nothing to ask.
  func forgot(_ gone: Set<DocumentID>) {
    guard let offered, case .offering(let offers, let isOpening) = state.phase, !isOpening else { return }
    let left = offered.works.filter { !gone.contains($0.work.id) }
    guard !left.isEmpty else { return show(OpenedDocument(file: offered.file, found: FoundWork())) }
    self.offered?.works = left
    let ids = Set(left.map(\.work.id.description))
    state.phase = .offering(offers.filter { ids.contains($0.id) }, isOpening: false)
  }

  func forgotEverything() { if let offered { forgot(Set(offered.works.map(\.work.id))) } }

  private func leaveEmpty() {
    asking?.cancel()
    (file, version, wanted, offered, state.phase) = (nil, nil, nil, nil, .empty)
    giveUp()
  }

  /// Waits until the file was read, for tests.
  public func opened() async { await opening?.value }

  /// - Parameter isGone: There is no file, or none that can be read.
  private func couldNotOpen(_ url: URL, _ error: any Error, isGone: Bool) {
    if error is IsShownElsewhere { return leaveEmpty() }
    if let open = error as? WorkIsOpen { return isOpenElsewhere(open) }
    switch error as? Problem {
    case .locked: state.phase = .locked(url, isWrong: false, isOpening: false)
    case .wrongPassword: state.phase = .locked(url, isWrong: true, isOpening: false)
    default:
      let document = wanted?.document
      (file, failure) = (nil, (url, error))
      state.phase = .empty
      if let document, isGone { return isMissing(document) }
      wanted = nil
      giveUp { _ in .notOpened(url, error) }
    }
  }

  /// There is no document for this window. If it was made for one it goes, and what there is to say
  /// is said in the window behind it.
  ///
  /// - Parameter notice: Made for the window that says it, because its buttons work there.
  private func giveUp(saying notice: (DocumentWindowController) -> Notice? = { _ in nil }) {
    if let onGiveUp, onGiveUp(self, notice) { return }
    if let notice = notice(self) { state.messages.say(notice) }
  }

  private func isOpenElsewhere(_ open: WorkIsOpen) {
    guard onOpenElsewhere(open.document) else {
      // Another copy of the app has it. The document itself can still be read here.
      return show(OpenedDocument(file: open.file, found: FoundWork(), problem: StoreProblem.openElsewhere))
    }
    leaveEmpty()
  }

  private func isMissing(_ document: Document) {
    (file, wanted, state.phase) = (nil, nil, .empty)
    giveUp { window in window.missing(document) }
  }

  /// Says that a document can't be found, and lets the person show where it is or forget the work on it.
  private func missing(_ document: Document) -> Notice {
    let words = Words.current.keeping
    return Notice(
      words.missing(document.title), id: Notice.opening + document.id.description,
      button: words.findIt, other: words.forgetWork
    ) { [weak self] answer in
      if answer == .action {
        self?.chooseFile(for: document)
      } else {
        self?.askToForget(document)
      }
    }
  }

  private func askToForget(_ document: Document) {
    let id = document.id.description
    state.forgetting = KeptDocument(id: id, name: document.title, detail: "")
    Task {
      guard let family = try? await engines.keeper.work.family(of: document.id), state.forgetting?.id == id
      else { return }
      state.forgetting?.otherWork = max(family.count - 1, 0)
    }
  }

  private func unlock(_ url: URL, with password: String) {
    state.phase = .locked(url, isWrong: false, isOpening: true)
    read(url, password: password)
  }

  /// Escape while there is no document: first what is being opened, and then what is said.
  func escapeEmpty() {
    if state.isOpening { cancelOpening() } else { state.messages.endShown(nil) }
  }

  private func cancelOpening() {
    opening?.cancel()
    leaveEmpty()
  }

  public func show(_ document: OpenedDocument) { show(prepare(document)) }

  /// A document with the views that show it, which nobody can see yet.
  private struct Prepared {
    let document: OpenedDocument
    let model: DocumentModel
    let stage: DocumentStage
  }

  private func prepare(_ document: OpenedDocument) -> Prepared {
    let model = DocumentModel(document, engines: engines, person: person, outbox: Outbox())
    let stage = DocumentStage(model, state)
    root.prepare(content: stage)
    return Prepared(document: document, model: model, stage: stage)
  }

  /// Somebody has called it off in the last moment.
  private func discard(_ prepared: Prepared) async {
    prepared.stage.removeFromSuperview()
    prepared.stage.desk.end()
    // Work that was only copied, because a file of it is lost, is kept once the window shows it and says what is missing.
    // Kept now, it would come without a word the next time, and the work it was copied from wouldn't come at all.
    if let restored = prepared.document.found.work, restored.isCopy {
      await prepared.model.saver.giveUp()
      try? await engines.keeper.work.forget([restored.work.document])
    }
    await prepared.model.close()
  }

  private func show(_ prepared: Prepared) {
    let (document, model, stage) = (prepared.document, prepared.model, prepared.stage)
    model.onPrint = { [weak self] in self?.showPrintPanel(for: $0, named: $1) }
    model.onOpenElsewhere = { [weak self] in self?.onOpenElsewhere($0) ?? false }
    model.onChoosePlace = { [weak self] in self?.chooseWhereToSaveSoon() }
    model.onReveal = { [weak self] file in
      if let onReveal = self?.onReveal { return onReveal(file) }
      NSWorkspace.shared.showInFinder(file)
    }
    // Not by way of this window: a copy can still be on its way when that has closed.
    model.isOpenSomewhere = isOpenSomewhere
    model.saver.onKept = { [weak self] in self?.onKept() }
    file = document.file.url
    (wanted, offered) = (nil, nil)
    onGiveUp = nil
    state.model = model
    self.stage = stage
    (stage.bar, stage.toolbar) = (bar, toolbar)
    root.set(content: stage)
    state.phase = .document
    window?.title = model.name
    window?.representedURL = nil
    stage.begin()
    window?.makeFirstResponder(stage.desk.view)
    // A document that is new here is among the recent ones from now on, also if nothing is done to it.
    if document.found.work == nil, document.found.question == nil, document.problem == nil, !document.isFresh {
      model.saver.touch()
    }
    model.lookForEarlier()
    model.readLikenesses()
    onKept()
  }

  private func showPrintPanel(for copy: CheckedCopy, named name: CopyName) {
    guard let window, !hasPanel else { return }
    let printing = Printing { [weak self] in self?.printing = nil }
    self.printing = printing
    if let onPrint { return onPrint(copy, name) }
    printing.run(copy, named: name, in: window)
  }

  /// Goes back to the empty window.
  func putAway() {
    fallSilent()
    stage?.desk.end()
    stage = nil
    state.model = nil
    state.card = nil
    file = nil
    if let empty { root.set(content: empty) }
    state.phase = .empty
    window?.title = "margin."
    if let window { window.makeFirstResponder(window) }
  }

  // MARK: The window

  /// The plus at the end of the Mac's own tabs.
  public override func newWindowForTab(_ sender: Any?) {
    guard let window, let new = onNewTab()?.window else { return }
    window.addTabbedWindow(new, ordered: .above)
    new.makeKeyAndOrderFront(nil)
  }

  /// The window stays until what was done in it is safe, which takes a moment nobody notices. If it
  /// can't be saved, the person decides.
  public func windowShouldClose(_ sender: NSWindow) -> Bool {
    guard let model else { return true }
    guard closing == nil else { return false }
    if model.hasInk, !Asking.mayLoseInk(isQuitting: false) { return false }
    // What was asked for is done, also if nobody watches it being written.
    if model.isWalking { model.hurry() } else { model.finishLargeStep() }
    model.takeLabels()
    guard !model.saver.isSettled || model.isWriting else { return true }
    let (isWriting, failed) = (model.isWriting, model.failedWrites)
    closing = Task {
      if isWriting {
        let isWritten = await finished(within: Self.patience) { await model.hasWritten(since: failed) }
        // Why a file couldn't be written is said in the window, so that has to stay.
        if isWritten == false || isWritten == nil && !Asking.mayLoseFiles(isQuitting: false) {
          closing = nil
          return
        }
      }
      let problem = await unsaved(within: Self.patience) { try await model.settle() }
      closing = nil
      if let problem, !Asking.mayCloseUnsaved(problem) { return }
      sender.close()
    }
    return false
  }

  /// How long a disk may take before someone is asked what to do.
  static let patience = Duration.seconds(8)

  public func windowWillClose(_ notification: Notification) {
    fallSilent()
    opening?.cancel()
    asking?.cancel()
    let model = model
    model?.rememberPlace()
    // From here on there is nothing to see any more.
    model?.readingPlace = nil
    stage?.desk.end()
    engines.keeper.finish { [onKept] in
      await model?.close()
      onKept()
    }
    onClose(self)
  }

  public func windowWillEnterFullScreen(_ notification: Notification) {
    // The empty toolbar would stay on the screen as an empty bar over ours.
    window?.toolbar?.isVisible = false
    state.isFullScreen = true
  }

  public func windowDidExitFullScreen(_ notification: Notification) {
    window?.toolbar?.isVisible = true
    state.isFullScreen = false
  }

  public func window(
    _ window: NSWindow,
    willUseFullScreenPresentationOptions options: NSApplication.PresentationOptions
  ) -> NSApplication.PresentationOptions {
    [.fullScreen, .autoHideMenuBar, .autoHideToolbar]
  }

  /// Keys that the part with the keyboard had no use for. Letters pick up tools, and everything else is
  /// for the paper, which is what the person is working on.
  public override func keyDown(with event: NSEvent) {
    let flags = event.modifierFlags.intersection([.command, .control, .option])
    if event.keyCode == 53, state.forgetting != nil {
      state.forgetting = nil
      return
    }
    if event.keyCode == 53, let model, model.sheet != nil { return model.leaveSheet() }
    if flags.isEmpty, let model, model.sheet == nil,
      let letter = event.charactersIgnoringModifiers?.first
    {
      // A capital begins a word and not a tool.
      if !event.modifierFlags.contains(.shift), !model.gridIsOpen, model.choose(letter: letter) { return }
      if event.keyCode == 53 {
        desk?.escape()
        return
      }
    }
    let first = window?.firstResponder
    if first !== desk?.view, !(first is NSText), desk?.keyDown(event) == true { return }
    super.keyDown(with: event)
  }
}

/// What lies in the window: the title bar, the toolbar and the content under each other, and our own sheets over all.
final class WindowRoot: NSView {
  private let state: WindowState
  private var content: NSView?
  private var bar: NSView?
  private var toolbar: NSView?
  private var sheets: NSView?
  private var cards: NSView?
  private let handle = BarHandle()
  /// The same between the tools, as in every toolbar of the Mac.
  private let toolbarHandle = BarHandle()
  private let ground = NSHostingView(rootView: DeskGround())

  init(_ state: WindowState) {
    self.state = state
    super.init(frame: .zero)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("Windows are built in code.") }

  override var isFlipped: Bool { true }

  func set(content: NSView, bar: NSView, toolbar: NSView, sheets: NSView, cards: NSView) {
    ground.safeAreaRegions = []
    ground.sizingOptions = []
    for part in [ground, content, toolbarHandle, toolbar, cards, handle, bar, sheets] { addSubview(part) }
    (self.content, self.bar, self.toolbar, self.sheets, self.cards) = (content, bar, toolbar, sheets, cards)
  }

  /// The window can be moved by its bar, also while a sheet lies over it.
  var grip: NSView { handle }

  /// Lays out what will be shown next, under what is shown now, and as large as it will be.
  func prepare(content new: NSView) {
    let bars = top + state.toolbarOfDocuments.height
    new.frame = CGRect(x: 0, y: bars, width: bounds.width, height: max(bounds.height - bars, 1))
    addSubview(new, positioned: .above, relativeTo: ground)
    new.layoutSubtreeIfNeeded()
  }

  func set(content new: NSView) {
    guard let old = content, old !== new else { return }
    if new.superview !== self { addSubview(new, positioned: .above, relativeTo: ground) }
    old.removeFromSuperview()
    content = new
    needsLayout = true
    layoutSubtreeIfNeeded()
  }

  private var watching: NSKeyValueObservation?

  /// The Mac's own tabs come and go without giving this view another size.
  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    watching = window?.observe(\.contentLayoutRect) { [weak self] _, _ in
      DispatchQueue.main.async { MainActor.assumeIsolated { self?.needsLayout = true } }
    }
  }

  /// Under our bar, and under the Mac's own tabs if there are any.
  private var top: CGFloat {
    let hasTabs = window?.tabGroup?.isTabBarVisible == true
    return hasTabs ? max(safeAreaInsets.top, Measure.bar) : Measure.bar
  }

  override func layout() {
    super.layout()
    if state.size != bounds.size, bounds.width > 1 { state.size = bounds.size }
    let (width, top) = (bounds.width, top)
    let tools = state.toolbar?.height ?? 0
    func under(_ y: CGFloat) -> CGRect { CGRect(x: 0, y: y, width: width, height: max(bounds.height - y, 1)) }
    ground.frame = bounds
    handle.frame = CGRect(x: 0, y: 0, width: width, height: Measure.bar)
    // The shadow of the last of them falls on what is under it.
    bar?.frame = CGRect(x: 0, y: 0, width: width, height: top + 24)
    toolbar?.frame = CGRect(x: 0, y: top, width: width, height: tools + 24)
    toolbarHandle.frame = CGRect(x: 0, y: top, width: width, height: tools)
    toolbar?.isHidden = tools == 0
    toolbarHandle.isHidden = tools == 0
    if state.deskTop != top + tools { state.deskTop = top + tools }
    content?.frame = under(top + tools)
    cards?.frame = under(top)
    sheets?.frame = bounds
  }
}
