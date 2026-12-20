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
  /// Copies from windows that are closed by now. Whoever took them may still be reading.
  private var handedOver: [(document: DocumentID, outbox: Outbox)] = []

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
  /// Opens the settings at a part of them.
  package var onSettings: (SettingsSection) -> Void = { _ in }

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
    controller.onJoin = { [weak self] files, window in self?.join(files, in: window) }
    controller.onFound = { [weak self] document, url, window in
      self?.free(window).open(document, at: url)
    }
    controller.onOpenRecent = { [weak self] id, window in
      if let document = self?.recents[id] { self?.open(document, in: window) }
    }
    controller.onOpenElsewhere = { [weak self] id in self?.comeForward(id) ?? false }
    controller.onForget = { [weak self] in try await self?.forget($0) }
    controller.onPractice = { [weak self] window in self?.openPractice(in: window) }
    controller.isOpenSomewhere = { [weak self] in self?.isOpen($0) ?? false }
    controller.onNewTab = { [weak self] in self?.make() }
    controller.onSettings = { [weak self] in self?.onSettings($0) }
    (controller.state.recents, controller.state.knowsRecents) = (recents.papers, recents.isKnown)
    all.append(controller)
    if let window = controller.window {
      if corner == .zero { window.center() }
      corner = window.cascadeTopLeft(from: corner)
    }
    for notice in unsaid { controller.state.messages.say(notice) }
    unsaid = []
    onMake?(controller)
    return controller
  }

  private func hasClosed(_ closed: DocumentWindowController) {
    all.removeAll { $0 === closed }
    handedOver.removeAll { !$0.outbox.hasFiles }
    if let model = closed.model, model.outbox.hasFiles, let document = model.saver.document {
      handedOver.append((document, model.outbox))
    }
    // Nobody may have read what was still to be said in it.
    for notice in closed.state.messages.all where notice.isAboutEverything { say(notice) }
  }

  // MARK: Opening

  /// Opens each file in a window of its own. One that is open already comes to the front instead.
  ///
  /// - Parameter asks: Whether somebody is asked before earlier work on one of them is shown.
  public func open(_ urls: [URL], in preferred: DocumentWindowController? = nil, asks: Bool = true) {
    for url in urls {
      if let open = all.first(where: { $0.shows(url) }) {
        open.window?.makeKeyAndOrderFront(nil)
        continue
      }
      free(preferred).open(url, asks: asks)
    }
  }

  /// Opens the made-up form, which is written first if nobody has asked for it before.
  func openPractice(in preferred: DocumentWindowController? = nil) {
    let form = engines.practice
    do {
      try form.writeIfMissing()
      // Whoever practises goes on with that.
      open([form.file], in: preferred, asks: false)
    } catch {
      let window = preferred ?? front ?? showEmpty()
      window.state.unsayOpening()
      window.state.messages.say(.notOpened(form.file, error))
    }
  }

  /// Whether a file is open in any window, or was added to what is open there.
  private func isOpen(_ file: URL) -> Bool {
    all.contains { $0.shows(file) || $0.model?.packet.isOriginal(file) == true }
  }

  /// Opens the first file, and adds the others at its end. One that can't be opened is left out and named, so that the
  /// others don't go with it. Whoever doesn't give the password of the first one has thought better of it.
  func join(_ files: [URL], in preferred: DocumentWindowController) {
    Task {
      var left = files
      var refused: [NotAdded] = []
      while !left.isEmpty {
        let first = left.removeFirst()
        open([first], in: preferred)
        guard let window = all.first(where: { $0.shows(first) }) else { return }
        // A file with a password waits for somebody, and a large one takes a moment.
        while window.model == nil, window.shows(first), all.contains(where: { $0 === window }) {
          try? await Task.sleep(for: .milliseconds(100))
        }
        // It may have another document by now.
        if let model = window.model, window.shows(first) {
          if !left.isEmpty || !refused.isEmpty {
            _ = model.insert(left, at: model.packet.pages.count, goesThere: false, besides: refused, joins: true)
          }
          return
        }
        guard let failure = window.failure, failure.file == first else { return }
        refused.append((first.lastPathComponent, failure.why))
      }
      guard refused.count > 1, let front else { return }
      front.state.unsayOpening()
      front.state.messages.say(DocumentModel.notAdded(refused))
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
    for said in empty.state.messages.all where !said.isAboutEverything { other.state.messages.say(said) }
    if let notice = notice(other) { other.state.messages.say(notice) }
    empty.window?.close()
    return true
  }

  /// Returns false if no window has this document.
  @discardableResult
  private func comeForward(_ document: DocumentID) -> Bool {
    guard let open = all.first(where: { $0.model?.saver.document == document || $0.isOpening(document) }) else {
      return false
    }
    open.window?.makeKeyAndOrderFront(nil)
    return true
  }

  // MARK: Saying something

  private func say(_ notice: Notice) {
    if let front { front.state.messages.say(notice) } else { unsaid.append(notice) }
  }

  private func unsay(_ id: String) {
    unsaid.removeAll { $0.message.id == id }
    for controller in all { controller.state.messages.unsay(id) }
  }

  private func showRecents() {
    for controller in all {
      (controller.state.recents, controller.state.knowsRecents) = (recents.papers, recents.isKnown)
    }
  }

  /// Waits until windows that were closed have saved their work, and the list of recent documents
  /// shows it.
  package func recentsAreUpToDate() async {
    await engines.keeper.everyWindowHasClosed()
    await recents.update()
  }

  // MARK: The end

  var areWriting: Bool { all.contains { $0.model?.isWriting == true } }

  /// Returns when no file is being written in any window any more. False if one couldn't be.
  func haveWritten() async -> Bool {
    var isAll = true
    for controller in all { if await controller.model?.hasWritten() == false { isAll = false } }
    return isAll
  }

  /// Returns when everything that was done in any window is safe, or throws what stopped it. One
  /// that fails doesn't stop the others.
  func saveAll() async throws {
    var problem: (any Error)?
    await engines.keeper.hasMoved()
    for controller in all {
      do { try await controller.model?.settle() } catch { problem = problem ?? error }
    }
    do { try await engines.keeper.settle() } catch { problem = problem ?? error }
    await engines.keeper.everyWindowHasClosed()
    do { try await person.save() } catch { problem = problem ?? error }
    if let problem { throw problem }
  }

  func closeAll() async {
    for controller in all { await controller.model?.close() }
  }

  // MARK: Forgetting

  /// Really deletes the work on one document, and whatever else there is of it: see `family`. Windows that show any of it
  /// are empty afterwards, also if it throws `StoreProblem.partlyForgotten`. If it throws anything else, nothing was
  /// deleted and nothing is closed.
  func forget(_ document: DocumentID) async throws {
    let family = try await engines.keeper.work.family(of: document).map(\.id)
    let gone = Set(family + [document])
    let open = all.filter { $0.model?.saver.document.map(gone.contains) ?? false }
    let left = try await Saver.stop(open.compactMap { $0.model?.saver }) {
      do { try await engines.keeper.forget(Array(gone)) } catch StoreProblem.noSuchDocument where !open.isEmpty {
        // It was opened and never changed.
      }
    }
    for controller in open {
      controller.model?.outbox.deleteAll()
      controller.putAway()
    }
    for copy in handedOver where gone.contains(copy.document) { copy.outbox.deleteAll() }
    for controller in all {
      controller.model?.forgot(gone)
      controller.forgot(gone)
    }
    await recents.update()
    if let left { throw left }
  }

  /// Really deletes everything, and puts away what is open of it. The same holds for what it throws.
  func forgetEverything() async throws {
    let kept = all.filter { $0.model?.saver.isInUse ?? false }
    let left = try await Saver.stop(kept.compactMap { $0.model?.saver }) {
      try await engines.keeper.forgetEverything()
    }
    // What was only opened, and not kept yet, can stay. There is nothing left to ask about it.
    for controller in all {
      controller.model?.question = nil
      controller.model?.earlier = []
      controller.model?.outbox.deleteAll()
      controller.forgotEverything()
    }
    for copy in handedOver { copy.outbox.deleteAll() }
    for controller in kept { controller.putAway() }
    // Only which folder it was. Nobody looks into it for this.
    Settled.finished.place = .notAsked
    person.wereForgotten()
    recents.wereForgotten()
    await recents.update()
    // Where nothing was kept of it, the window that shows it has stayed, and so does the file under it.
    if !isOpen(engines.practice.file) {
      do { try engines.practice.delete() } catch { throw left ?? .partlyForgotten(error, goesOn: false) }
    }
    if let left { throw left }
  }
}

extension Windows: KeeperListening {
  func keptElsewhere() { Task { await recents.update() } }
  func storeWasReplaced() { Task { await recents.update() } }
}
