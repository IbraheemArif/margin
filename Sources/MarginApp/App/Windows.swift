import AppKit
import MarginUI
import PrivateStore

/// All windows, and which file is open in which.
@MainActor
public final class Windows {
  private let engines: Engines
  private let person: Person
  public private(set) var all: [DocumentWindowController] = []
  let recents: Recents
  /// What was to be said before there was a window to say it in.
  private var unsaid: [Notice] = []
  private var corner = NSPoint.zero

  public init(engines: Engines, person: Person) {
    self.engines = engines
    self.person = person
    recents = Recents(engines.keeper)
    recents.onChange = { [weak self] in self?.showRecents() }
    engines.keeper.say = { [weak self] in self?.say($0) }
    engines.keeper.unsay = { [weak self] in self?.unsay($0) }
    engines.keeper.add(self)
  }

  /// Tools for developers are told of each window before it is shown.
  package var onMake: ((DocumentWindowController) -> Void)?

  /// Those that can be seen, from the front to the back. Settings, help and other apps may lie over
  /// all of them.
  private var inOrder: [DocumentWindowController] {
    NSApplication.shared.orderedWindows.compactMap { window in
      all.first { $0.window === window }
    }
  }

  /// The one the person works in.
  var front: DocumentWindowController? { inOrder.first ?? all.last }

  @discardableResult
  func showEmpty() -> DocumentWindowController {
    let controller = make()
    controller.showWindow(nil)
    return controller
  }

  package func make() -> DocumentWindowController {
    let controller = DocumentWindowController(engines: engines, person: person)
    controller.onClose = { [weak self] closed in self?.hasClosed(closed) }
    controller.onKept = { [weak self] in Task { await self?.recents.update() } }
    controller.onOpen = { [weak self] urls, window in self?.open(urls, in: window) }
    controller.onFound = { [weak self] document, url, window in
      self?.free(window).open(document, at: url)
    }
    controller.onOpenRecent = { [weak self] id, window in
      if let document = self?.recents[id] { self?.open(document, in: window) }
    }
    controller.onOpenElsewhere = { [weak self] id in self?.comeForward(id) ?? false }
    controller.onForget = { [weak self] in try await self?.forget($0) }
    controller.onNewTab = { [weak self] in self?.make() }
    controller.state.recents = recents.papers
    all.append(controller)
    if let window = controller.window {
      if corner == .zero { window.center() }
      corner = window.cascadeTopLeft(from: corner)
    }
    for notice in unsaid { controller.state.say(notice) }
    unsaid = []
    onMake?(controller)
    return controller
  }

  private func hasClosed(_ closed: DocumentWindowController) {
    all.removeAll { $0 === closed }
    // Nobody may have read what was still to be said in it.
    for notice in closed.state.notices where notice.isAboutEverything { say(notice) }
  }

  // MARK: Opening

  /// Opens each file in a window of its own. One that is open already comes to the front instead.
  public func open(_ urls: [URL], in preferred: DocumentWindowController? = nil) {
    for url in urls {
      if let open = all.first(where: { $0.shows(url) }) {
        open.window?.makeKeyAndOrderFront(nil)
        continue
      }
      free(preferred).open(url)
    }
  }

  /// Opens a document with the work that was done on it, wherever its file is now.
  func open(_ document: Document, in preferred: DocumentWindowController? = nil) {
    if !comeForward(document.id) { free(preferred).open(document) }
  }

  private func free(_ preferred: DocumentWindowController?) -> DocumentWindowController {
    let free = preferred?.isFree == true ? preferred : (inOrder + all).first { $0.isFree }
    let controller = free ?? make()
    if free == nil {
      controller.onGiveUp = { [weak self] in self?.giveUp($0, saying: $1) ?? false }
    }
    controller.showWindow(nil)
    return controller
  }

  /// A window was made for a file, and there is nothing to show in it. It goes, and the one behind it
  /// says why. The only window of the app stays.
  private func giveUp(
    _ empty: DocumentWindowController, saying notice: (DocumentWindowController) -> Notice?
  ) -> Bool {
    guard let other = (inOrder + all).first(where: { $0 !== empty }) else { return false }
    // It may have been told something about another file that was opened together with this one.
    for said in empty.state.notices where !said.isAboutEverything { other.state.say(said) }
    if let notice = notice(other) { other.state.say(notice) }
    empty.window?.close()
    return true
  }

  /// Returns false if no window has this document.
  @discardableResult
  private func comeForward(_ document: DocumentID) -> Bool {
    guard let open = all.first(where: { $0.model?.saver.document == document }) else {
      return false
    }
    open.window?.makeKeyAndOrderFront(nil)
    return true
  }

  // MARK: Saying something

  private func say(_ notice: Notice) {
    if let front { front.state.say(notice) } else { unsaid.append(notice) }
  }

  private func unsay(_ id: String) {
    unsaid.removeAll { $0.message.id == id }
    for controller in all { controller.state.unsay(id) }
  }

  private func showRecents() {
    for controller in all { controller.state.recents = recents.papers }
  }

  /// Waits until windows that were closed have saved their work, and the list of recent documents
  /// shows it.
  package func recentsAreUpToDate() async {
    await engines.keeper.everyWindowHasClosed()
    await recents.update()
  }

  // MARK: The end

  /// Returns when everything that was done in any window is safe, or throws what stopped it. One
  /// that fails doesn't stop the others.
  func saveAll() async throws {
    var problem: (any Error)?
    await engines.keeper.hasMoved()
    for controller in all {
      do { try await controller.model?.settle() } catch { problem = problem ?? error }
    }
    await engines.keeper.everyWindowHasClosed()
    do { try await person.save() } catch { problem = problem ?? error }
    if let problem { throw problem }
  }

  func closeAll() async {
    for controller in all { await controller.model?.close() }
  }

  // MARK: Forgetting

  /// Really deletes the work on one document. A window that shows it is empty afterwards.
  func forget(_ document: DocumentID) async throws {
    if let open = all.first(where: { $0.model?.saver.document == document }) {
      try await open.forgetOpenDocument()
    } else {
      try await engines.keeper.forget(document)
    }
    for controller in all { controller.model?.forgot(document) }
    await recents.update()
  }

  /// Really deletes everything, and puts away what is open of it. If it throws, nothing was deleted
  /// and nothing is closed.
  func forgetEverything() async throws {
    let kept = all.filter { $0.model.map { $0.saver.standing != .nothingYet } ?? false }
    try await Saver.stop(kept.compactMap { $0.model?.saver }) {
      try await engines.keeper.forgetEverything()
    }
    for controller in kept {
      controller.model?.outbox.empty()
      controller.putAway()
    }
    // What was only opened, and not kept yet, can stay. There is nothing left to ask about it.
    for controller in all { controller.model?.question = nil }
    person.wereForgotten()
    await recents.update()
  }
}

extension Windows: KeeperListening {
  func keptElsewhere() { Task { await recents.update() } }
  func storeWasReplaced() { Task { await recents.update() } }
}
