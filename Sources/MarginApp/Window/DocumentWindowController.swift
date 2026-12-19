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
  private let root = WindowRoot()
  private(set) var stage: DocumentStage?
  private var bar: OverlayHost<BarPart>?
  private(set) var findIsOpen = false
  private(set) var sheets: OverlayHost<SheetPart>?
  private var empty: OverlayHost<EmptyPart>?
  var share: SharePicker?
  private var printing: Printing?
  /// Tools for developers take the copy here, so that no panel opens.
  package var onPrint: ((CheckedCopy) -> Void)?
  /// Tools for developers have one of their own, so that they never touch what someone copied.
  package var clipboard = NSPasteboard.general
  private var opening: Task<Void, Never>?

  /// The window has closed.
  var onClose: (DocumentWindowController) -> Void = { _ in }
  /// Something changed that other windows show too.
  var onKept: () -> Void = {}
  /// Someone asked for another file, which may be open elsewhere.
  var onOpen: ([URL], DocumentWindowController) -> Void = { _, _ in }
  /// The same for one of the recent documents.
  var onOpenRecent: (String, DocumentWindowController) -> Void = { _, _ in }
  /// Work that was asked for here is open already. Brings its window to the front if it is one of
  /// this app's, and returns false if not.
  var onOpenElsewhere: (DocumentID) -> Bool = { _ in false }

  public var model: DocumentModel? { state.model }
  public var desk: DeskController? { stage?.desk }
  var onForget: (DocumentID) async throws -> Void = { _ in }
  /// Makes an empty window that can become a tab of this one.
  var onNewTab: () -> DocumentWindowController? = { nil }
  /// What the window shows or is about to show.
  private(set) var file: URL?
  /// The work someone asked for, until it is open.
  private var wanted: Document?
  /// It was made for one file, and has no use if that is open already.
  var isOnlyForOneFile = false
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
        onOpenRecent: { [weak self] id in
          if let self { self.onOpenRecent(id, self) }
        },
        onDrop: { [weak self] providers in
          DroppedFiles.read(providers) { urls in
            guard let self else { return }
            self.onOpen(urls, self)
          }
        }))
    empty.takesAll = true
    let bar = OverlayHost(
      BarPart(
        state: state, keeper: engines.keeper,
        zoom: { [weak self] in self?.desk?.place },
        onZoom: { [weak self] in self?.desk?.setZoom($0) },
        onFit: { [weak self] in self?.desk?.fit($0) }))
    bar.isBesideTyping = true
    let sheets = OverlayHost(
      SheetPart(
        state: state, person: person,
        onPassword: { [weak self] url, password in self?.unlock(url, with: password) },
        onCancelPassword: { [weak self] in self?.cancelOpening() },
        onShare: { [weak self] in self?.shareCopy() },
        onSave: { [weak self] in self?.chooseWhereToSave() },
        onPrint: { [weak self] in self?.model?.printAnyway() },
        onForget: { [weak self] in self?.forget() }))
    sheets.takesAll = true
    (self.empty, self.bar, self.sheets) = (empty, bar, sheets)
    root.set(content: empty, bar: bar, sheets: sheets)
    followSheets()
    followFind()
  }

  /// The keyboard goes to the find field when it opens, and when it closes back to where it was.
  /// Meanwhile it stays wherever the person puts it, whatever is found.
  private func followFind() {
    let isOpen = withObservationTracking {
      state.model?.find.isOpen == true
    } onChange: { [weak self] in
      DispatchQueue.main.async { MainActor.assumeIsolated { self?.followFind() } }
    }
    guard isOpen != findIsOpen else { return }
    findIsOpen = isOpen
    if isOpen { return goToFindField() }
    let first = window?.firstResponder
    if first === window || bar.map({ (first as? NSView)?.isDescendant(of: $0) == true }) == true {
      desk?.takeKeyboard()
    }
  }

  func goToFindField() {
    guard let bar, (window?.firstResponder as? NSView)?.isDescendant(of: bar) != true else {
      return
    }
    bar.layoutSubtreeIfNeeded()
    // SwiftUI moves the keyboard only within a view that has it already.
    window?.makeFirstResponder(bar.firstField ?? bar)
  }

  /// The views of a sheet lie over everything, so they are hidden while there is none.
  private func followSheets() {
    let hasSheet = withObservationTracking {
      if case .locked = state.phase { return true }
      return state.model?.sheet != nil || state.forgetting != nil
    } onChange: { [weak self] in
      DispatchQueue.main.async { MainActor.assumeIsolated { self?.followSheets() } }
    }
    guard let sheets else { return }
    if hasSheet {
      sheets.takesAll = true
      sheets.isHidden = false
      // Escape and Return are for the sheet now, and not for the page under it.
      if let first = window?.firstResponder as? NSView, !first.isDescendant(of: sheets) {
        sheets.layoutSubtreeIfNeeded()
        window?.makeFirstResponder(sheets.firstField ?? sheets)
      }
    } else {
      // It still has to be seen going.
      sheets.takesAll = false
      let first = window?.firstResponder
      if first is NSWindow || (first as? NSView)?.isDescendant(of: sheets) != false {
        window?.makeFirstResponder(desk?.view)
      }
    }
  }

  // MARK: Opening

  /// Whether a file can be opened here without putting another one away.
  var isFree: Bool { state.phase == .empty }

  func shows(_ url: URL) -> Bool {
    guard let file else { return false }
    return file.isSameFile(as: url)
  }

  public func open(_ url: URL, password: String? = nil) {
    if password == nil { wanted = nil }
    read(url, password: password)
  }

  /// Opens a document with the work that was done on it, also if its file was renamed or moved.
  func open(_ document: Document) {
    wanted = document
    state.unsay(Notice.opening)
    state.phase = .opening(document.title)
    opening = Task { [weak self] in
      // Looking for it can wait for a disk that has gone to sleep.
      let url = await Task.detached(priority: .userInitiated) { document.locate() }.value
      guard !Task.isCancelled, let self else { return }
      if let url { self.read(url) } else { self.isMissing(document) }
    }
  }

  /// Someone showed where a document has gone.
  func open(_ document: Document, at url: URL) {
    wanted = document
    read(url)
  }

  private func read(_ url: URL, password: String? = nil) {
    file = url
    state.unsay(Notice.opening)
    if password == nil { state.phase = .opening(url.lastPathComponent) }
    opening = Task { [weak self, engines, wanted] in
      do {
        let document = try await OpenedDocument.open(
          url, password: password, wanted: wanted, engines: engines)
        guard !Task.isCancelled else { return }
        self?.show(document)
      } catch {
        guard !Task.isCancelled else { return }
        self?.couldNotOpen(url, error)
      }
    }
  }

  /// Waits until the file was read, for tests.
  public func opened() async { await opening?.value }

  private func couldNotOpen(_ url: URL, _ error: any Error) {
    if let open = error as? WorkIsOpen { return isOpenElsewhere(open) }
    switch error as? Problem {
    case .locked: state.phase = .locked(url, isWrong: false, isOpening: false)
    case .wrongPassword: state.phase = .locked(url, isWrong: true, isOpening: false)
    default:
      let document = wanted
      file = nil
      state.phase = .empty
      // It was found a moment ago, so what was found may have been a name without a file.
      if let document, !FileManager.default.isReadableFile(atPath: url.path) {
        return isMissing(document)
      }
      wanted = nil
      state.say(
        Notice(
          Words.Saying(
            "“\(url.lastPathComponent)” can’t be opened.", error.localizedDescription),
          id: Notice.opening))
    }
  }

  private func isOpenElsewhere(_ open: WorkIsOpen) {
    guard onOpenElsewhere(open.document) else {
      // Another copy of the app has it. The document itself can still be read here.
      return show(OpenedDocument(file: open.file, found: .none, problem: StoreProblem.openElsewhere))
    }
    (file, wanted, state.phase) = (nil, nil, .empty)
    if isOnlyForOneFile { window?.close() }
  }

  private func isMissing(_ document: Document) {
    (file, wanted, state.phase) = (nil, nil, .empty)
    let words = Words.current.keeping
    state.say(
      Notice(
        words.missing(document.title), id: Notice.opening, button: words.findIt, other: words.forgetWork
      ) { [weak self] answer in
        if answer == .action {
          self?.chooseFile(for: document)
        } else {
          self?.state.forgetting = KeptDocument(
            id: document.id.description, name: document.title, detail: "")
        }
      })
  }

  private func unlock(_ url: URL, with password: String) {
    state.phase = .locked(url, isWrong: false, isOpening: true)
    open(url, password: password)
  }

  private func cancelOpening() {
    opening?.cancel()
    (file, wanted) = (nil, nil)
    state.phase = .empty
  }

  public func show(_ document: OpenedDocument) {
    let model = DocumentModel(document, engines: engines, person: person, outbox: Outbox())
    model.onPrint = { [weak self] in self?.showPrintPanel(for: $0) }
    model.onOpenElsewhere = { [weak self] in self?.onOpenElsewhere($0) ?? false }
    model.saver.onFirstKept = { [weak self] in self?.onKept() }
    file = document.file.url
    wanted = nil
    state.model = model
    let stage = DocumentStage(model, state)
    self.stage = stage
    root.set(content: stage)
    state.phase = .document
    window?.title = model.name
    window?.representedURL = nil
    stage.begin()
    window?.makeFirstResponder(stage.desk.view)
    // A document that is new here is among the recent ones from now on, also if nothing is done to it.
    if case .none = document.found, document.problem == nil { model.keepSoon() }
    onKept()
  }

  private func showPrintPanel(for copy: CheckedCopy) {
    guard let window, let model else { return }
    if let onPrint { return onPrint(copy) }
    let printing = Printing { [weak self] in self?.printing = nil }
    self.printing = printing
    printing.run(copy, named: model.name, in: window)
  }

  /// Goes back to the empty window.
  func putAway() {
    stage?.desk.end()
    stage = nil
    state.model = nil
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
    guard let model, !model.saver.isSettled else { return true }
    guard closing == nil else { return false }
    closing = Task {
      let problem = await unsaved(within: Self.patience) { try await model.settle() }
      closing = nil
      if let problem, engines.keeper.lasts, !Asking.mayCloseUnsaved(problem) { return }
      sender.close()
    }
    return false
  }

  /// How long a disk may take before someone is asked what to do.
  static let patience = Duration.seconds(8)

  public func windowWillClose(_ notification: Notification) {
    opening?.cancel()
    let model = model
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

  /// Keys that nobody had a use for. Letters pick up tools, and after a press on a button beside the
  /// paper all others still mean the paper, or the text that was being typed.
  public override func keyDown(with event: NSEvent) {
    let flags = event.modifierFlags.intersection([.command, .control, .option])
    if event.keyCode == 53, state.forgetting != nil {
      state.forgetting = nil
      return
    }
    if event.keyCode == 53, let model, model.sheet != nil { return model.closeSheet() }
    let first = window?.firstResponder
    let isInStrip = stage?.isInStrip == true
    let isElsewhere = first !== desk?.view && !(first is NSText) && !isInStrip
    if isElsewhere, model?.sheet == nil, desk?.typing.takeKey(event) == true { return }
    if flags.isEmpty, let model, model.sheet == nil,
      let letter = event.charactersIgnoringModifiers?.first
    {
      // A capital begins a word and not a tool.
      if !event.modifierFlags.contains(.shift), model.choose(letter: letter) { return }
      if event.keyCode == 53 {
        desk?.escape()
        return
      }
      if isInStrip, event.specialKey == .tab { return desk?.tab(backwards: false) ?? () }
    }
    if isElsewhere, desk?.keyDown(event) == true { return }
    super.keyDown(with: event)
  }
}

extension NSView {
  /// The first place to type in, among everything in this view.
  fileprivate var firstField: NSTextField? {
    for view in subviews {
      if let field = view as? NSTextField, field.isEditable { return field }
      if let field = view.firstField { return field }
    }
    return nil
  }
}

/// What lies in the window: the content, the bar over it, and our own sheets over both.
final class WindowRoot: NSView {
  private var content: NSView?
  private var bar: NSView?
  private var sheets: NSView?
  private let handle = BarHandle()
  private let ground = NSHostingView(rootView: DeskGround())

  override var isFlipped: Bool { true }

  func set(content: NSView, bar: NSView, sheets: NSView) {
    ground.safeAreaRegions = []
    ground.sizingOptions = []
    for part in [ground, content, handle, bar, sheets] { addSubview(part) }
    (self.content, self.bar, self.sheets) = (content, bar, sheets)
  }

  func set(content new: NSView) {
    guard let old = content, old !== new else { return }
    addSubview(new, positioned: .above, relativeTo: ground)
    old.removeFromSuperview()
    content = new
    needsLayout = true
    layoutSubtreeIfNeeded()
  }

  /// Under our bar, and under the Mac's own tabs if there are any.
  private var top: CGFloat {
    let hasTabs = window?.tabGroup?.isTabBarVisible == true
    return hasTabs ? max(safeAreaInsets.top, Measure.bar) : Measure.bar
  }

  override func layout() {
    super.layout()
    let top = top
    ground.frame = bounds
    handle.frame = CGRect(x: 0, y: 0, width: bounds.width, height: Measure.bar)
    content?.frame = CGRect(x: 0, y: top, width: bounds.width, height: max(bounds.height - top, 1))
    // Its shadow falls on what is under it.
    bar?.frame = CGRect(x: 0, y: 0, width: bounds.width, height: top + 24)
    sheets?.frame = bounds
  }
}
