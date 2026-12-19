import AppKit
import MarginCore
import MarginUI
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

  public var model: DocumentModel? { state.model }
  public var desk: DeskController? { stage?.desk }
  /// Makes an empty window that can become a tab of this one.
  var onNewTab: () -> DocumentWindowController? = { nil }
  /// What the window shows or is about to show.
  private(set) var file: URL?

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
        onOpenRecent: { [weak self] in self?.openRecent($0) },
        onDrop: { [weak self] providers in
          DroppedFiles.read(providers) { urls in
            guard let self else { return }
            self.onOpen(urls, self)
          }
        }, onMessage: {}))
    empty.takesAll = true
    let words = Words.current.bar
    let bar = OverlayHost(
      BarPart(
        state: state, status: engines.work.lastsAfterQuitting ? words.kept : words.keptForNow,
        zoom: { [weak self] in self?.desk?.place },
        onZoom: { [weak self] in self?.desk?.setZoom($0) },
        onFit: { [weak self] in self?.desk?.fit($0) }))
    let sheets = OverlayHost(
      SheetPart(
        state: state, person: person,
        onPassword: { [weak self] url, password in self?.unlock(url, with: password) },
        onCancelPassword: { [weak self] in self?.cancelOpening() },
        onShare: { [weak self] in self?.shareCopy() },
        onSave: { [weak self] in self?.chooseWhereToSave() },
        onPrint: { [weak self] in self?.model?.printAnyway() },
        onForget: { [weak self] in self?.forget($0) }))
    sheets.takesAll = true
    (self.empty, self.bar, self.sheets) = (empty, bar, sheets)
    root.set(content: empty, bar: bar, sheets: sheets)
    followSheets()
    followFind()
  }

  /// Typing goes to the find field when it opens, and back to the pages when it closes.
  private func followFind() {
    let isOpen = withObservationTracking {
      state.model?.find.isOpen == true
    } onChange: { [weak self] in
      DispatchQueue.main.async { MainActor.assumeIsolated { self?.followFind() } }
    }
    guard let bar, let window, let desk else { return }
    let isInBar = (window.firstResponder as? NSView)?.isDescendant(of: bar) == true
    if isOpen, !isInBar {
      bar.layoutSubtreeIfNeeded()
      // SwiftUI moves the keyboard only within a view that has it already.
      window.makeFirstResponder(bar.firstField ?? bar)
    } else if !isOpen, isInBar {
      window.makeFirstResponder(desk.view)
    }
  }

  /// The views of a sheet lie over everything, so they are hidden while there is none.
  private func followSheets() {
    let hasSheet = withObservationTracking {
      if case .locked = state.phase { return true }
      return state.model?.sheet != nil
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
    file = url
    state.message = nil
    if password == nil { state.phase = .opening(url.lastPathComponent) }
    opening = Task { [weak self, engines] in
      do {
        let document = try await OpenedDocument.open(url, password: password, engines: engines)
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
    switch error as? Problem {
    case .locked: state.phase = .locked(url, isWrong: false, isOpening: false)
    case .wrongPassword: state.phase = .locked(url, isWrong: true, isOpening: false)
    default:
      file = nil
      state.phase = .empty
      state.message = MarginMessage(
        kind: .problem, title: "“\(url.lastPathComponent)” can’t be opened.",
        detail: error.localizedDescription)
    }
  }

  private func unlock(_ url: URL, with password: String) {
    state.phase = .locked(url, isWrong: false, isOpening: true)
    open(url, password: password)
  }

  private func cancelOpening() {
    opening?.cancel()
    file = nil
    state.phase = .empty
  }

  public func show(_ document: OpenedDocument) {
    let model = DocumentModel(document, engines: engines, person: person, outbox: Outbox())
    model.onPrint = { [weak self] in self?.showPrintPanel(for: $0) }
    file = document.url
    state.model = model
    let stage = DocumentStage(model)
    self.stage = stage
    root.set(content: stage)
    state.phase = .document
    window?.title = document.name
    window?.representedURL = nil
    stage.begin()
    window?.makeFirstResponder(stage.desk.view)
    model.keepSoon()
    onKept()
  }

  private func showPrintPanel(for copy: CheckedCopy) {
    guard let window, let model else { return }
    if let onPrint { return onPrint(copy) }
    let printing = Printing { [weak self] in self?.printing = nil }
    self.printing = printing
    printing.run(copy, named: model.name, in: window)
  }

  private func openRecent(_ id: String) {
    guard let digest = ContentDigest(hex: id) else { return }
    Task {
      guard let kept = try? await engines.work.work(on: digest) else { return }
      onOpen([kept.url], self)
    }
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

  public func windowWillClose(_ notification: Notification) {
    opening?.cancel()
    let model = model
    stage?.desk.end()
    Task {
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

  /// Letters pick up tools, wherever in the window the keyboard is.
  public override func keyDown(with event: NSEvent) {
    let flags = event.modifierFlags.intersection([.command, .control, .option])
    if event.keyCode == 53, let model, model.sheet != nil { return model.closeSheet() }
    if flags.isEmpty, let model, model.sheet == nil,
      let letter = event.charactersIgnoringModifiers?.first
    {
      if let tool = TrayTool(key: letter) { return model.choose(tool) }
      if event.keyCode == 53 {
        desk?.escape()
        return
      }
      if event.specialKey == .tab { return model.goToNextBlank() }
    }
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
