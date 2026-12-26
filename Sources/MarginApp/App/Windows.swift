import AppKit
import MarginCore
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
  /// The store doesn't open. Every window says so that has nothing else to show, and not only the one in front.
  private var closedStore: Notice?
  private var corner = NSPoint.zero
  /// The last window that comes to the front because of a file. The next one waits for it, so that they come in the order
  /// in which somebody asked for them, however quick their disks are.
  private var coming: Task<Void, Never>?
  /// Copies from windows that are closed by now. Whoever took them may still be reading.
  private var handedOver: [(document: DocumentID, outbox: Outbox)] = []
  /// Documents that were forgotten while a file of theirs was still being written. No window shows them any more.
  private var stillWriting: [DocumentModel] = []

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
      guard let free = self?.free(window) else { return }
      free.showWindow(nil)
      free.open(document, at: url)
    }
    controller.onOpenRecent = { [weak self] id, window in
      if let document = self?.recents[id] { self?.open(document, in: window) }
    }
    controller.onOpenElsewhere = { [weak self] id in self?.comeForward(id) ?? false }
    controller.onForget = { [weak self] in try await self?.forget($0) }
    controller.onPractice = { [weak self] window in self?.openPractice(in: window) }
    controller.isOpenSomewhere = { [weak self] in await self?.isOpen($0) ?? false }
    controller.onNewTab = { [weak self] in self?.make() }
    controller.onSettings = { [weak self] in self?.onSettings($0) }
    controller.state.messages.store = closedStore
    recentCommands[ObjectIdentifier(controller)] = commands(in: controller)
    all.append(controller)
    showRecents(in: controller)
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
    recentCommands[ObjectIdentifier(closed)] = nil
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
    for url in urls { open(url, in: preferred, asks: asks) }
  }

  /// - Returns: The window that the file was given to. Another one may turn out to have it, see `shownElsewhere`.
  @discardableResult
  private func open(_ url: URL, in preferred: DocumentWindowController?, asks: Bool) -> DocumentWindowController {
    if let open = all.first(where: { $0.isOpening(url) }) {
      comeForward(open)
      return open
    }
    // One that is open already is only brought forward once its disk has said that it is still the same. Until then an
    // empty window stays free for the next file, and keeps what is said in it.
    let window = isShownByName(url) ? makeForFile() : free(preferred)
    window.open(url, asks: asks) { [weak self, weak window] version in
      self?.all.first { $0 !== window && $0.shows(url, version) }
    }
    comeForward(window)
    return window
  }

  /// How long a window that is made for a file isn't seen, because another one may show the file already. Nearly every
  /// disk has said so long before.
  private static let moment = Duration.milliseconds(150)

  /// Brings the window for a file to the front, or the one that turns out to show it.
  private func comeForward(_ window: DocumentWindowController) {
    let answer = Task { await finished(within: Self.moment) { await window.shownElsewhere() } }
    coming = Task { [weak self, coming] in
      await coming?.value
      let answer = await answer.value
      self?.show((answer ?? nil) ?? window)
      guard answer == nil else { return }
      // The disk takes its time. Nobody waits for that, and the window says what it is opening.
      Task { [weak self] in if let other = await window.shownElsewhere() { self?.show(other) } }
    }
  }

  /// It may have been closed meanwhile.
  private func show(_ window: DocumentWindowController) {
    if all.contains(where: { $0 === window }) { window.window?.makeKeyAndOrderFront(nil) }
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
  ///
  /// Its disk is asked for that, and somebody can open another file until it answers. So it is asked again until nothing
  /// has changed meanwhile, and the answer holds for the moment in which this returns.
  private func isOpen(_ file: URL) async -> Bool {
    while true {
      // One that is just being opened mostly says in a moment which file it is. Nobody waits longer for it: this file is
      // on a disk that answers, or else it isn't written to either.
      let opening = all.filter { $0.file != nil && $0.model == nil && $0.version == nil }
      if !opening.isEmpty {
        await finished(within: Self.moment) { for window in opening { _ = await window.shownElsewhere() } }
      }
      let files = filesInUse
      // Whoever wants to write there must not do it if nobody knows.
      guard let isOne = try? await DiskThreads.run({ files.have(file) }), !isOne else { return true }
      if files == filesInUse { return false }
    }
  }

  private var filesInUse: FilesInUse {
    FilesInUse(
      open: all.compactMap { window in
        window.file.map { FilesInUse.Open(url: $0, version: window.model?.file.version ?? window.version) }
      }, originals: all.flatMap { $0.model?.packet.everyOriginal ?? [] })
  }

  /// Opens the first file, and adds the others at its end. One that can't be opened is left out and named, so that the
  /// others don't go with it. Whoever doesn't give the password of the first one has thought better of it.
  func join(_ files: [URL], in preferred: DocumentWindowController) {
    Task {
      var left = files
      var refused: [NotAdded] = []
      while !left.isEmpty {
        let first = left.removeFirst()
        let opened = open(first, in: preferred, asks: true)
        let window = await opened.shownElsewhere() ?? opened
        let place = window === opened ? first : window.file
        // A file with a password waits for somebody, and a large one takes a moment.
        while window.model == nil, window.file == place, all.contains(where: { $0 === window }) {
          try? await Task.sleep(for: .milliseconds(100))
        }
        // It may have another document by now.
        if let model = window.model, window.file == place {
          if !left.isEmpty || !refused.isEmpty {
            _ = model.insert(left, at: model.packet.pages.count, goesThere: false, besides: refused, joins: true)
          }
          return
        }
        guard let failure = window.failure, failure.file == first else { return }
        refused.append((first.title, failure.why))
      }
      guard refused.count > 1, let front else { return }
      front.state.unsayOpening()
      front.state.messages.say(DocumentModel.notAdded(refused))
    }
  }

  /// Opens a document with the work that was done on it, wherever its file is now.
  func open(_ document: Document, in preferred: DocumentWindowController? = nil) {
    guard !comeForward(document.id) else { return }
    let window = free(preferred)
    window.showWindow(nil)
    window.open(document)
  }

  /// A window that has nothing to show. Whoever takes it shows it.
  private func free(_ preferred: DocumentWindowController?) -> DocumentWindowController {
    let free = preferred?.isFree == true ? preferred : (inOrder + all).first { $0.isFree }
    return free ?? makeForFile()
  }

  /// Whether a window shows a file of this name, or one that lay there. No disk is asked for that.
  private func isShownByName(_ url: URL) -> Bool { all.contains { $0.model != nil && $0.file?.path == url.path } }

  /// A window that goes again if there turns out to be nothing to show in it. Nobody sees it before.
  private func makeForFile() -> DocumentWindowController {
    let controller = make()
    controller.onGiveUp = { [weak self] in self?.giveUp($0, saying: $1) ?? false }
    return controller
  }

  /// A window was made for a file, and there is nothing to show in it. It goes, and the one behind it
  /// says why. The only window of the app stays.
  private func giveUp(
    _ empty: DocumentWindowController, saying notice: (DocumentWindowController) -> Notice?
  ) -> Bool {
    guard let other = (inOrder + all).first(where: { $0 !== empty }) else {
      // From now on it is an empty window like any other.
      empty.onGiveUp = nil
      return false
    }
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
    if notice.id == Notice.store {
      closedStore = notice
      for controller in all { controller.state.messages.store = notice }
    }
    if let front { front.state.messages.say(notice) } else { unsaid.append(notice) }
  }

  private func unsay(_ id: String) {
    if id == Notice.store { closedStore = nil }
    unsaid.removeAll { $0.message.id == id }
    for controller in all { controller.state.messages.unsay(id) }
  }

  private func showRecents() { all.forEach(showRecents) }

  private func showRecents(in controller: DocumentWindowController) {
    let commands = recentCommands[ObjectIdentifier(controller)]
    controller.state.recents = recents.papers.map { paper in
      var paper = paper
      paper.commands = commands
      return paper
    }
    controller.state.knowsRecents = recents.isKnown
  }

  // MARK: The rows of recent documents

  private var recentCommands: [ObjectIdentifier: RecentCommands] = [:]

  private func commands(in controller: DocumentWindowController) -> RecentCommands {
    RecentCommands { [weak self] id in
      self?.recents.look(at: id)
    } onShow: { [weak self, weak controller] id in
      if let self, let controller { showInFinder(id, in: controller) }
    } onForget: { [weak self, weak controller] id in
      if let self, let controller { askToForget(id, in: controller) }
    }
  }

  private func showInFinder(_ id: String, in controller: DocumentWindowController) {
    guard let document = recents[id] else { return }
    Task { [weak controller] in
      guard let file = (try? await DiskThreads.run { document.locate() }) ?? nil else {
        // The row says so.
        return recents.look(at: id)
      }
      if let onReveal = controller?.onReveal { onReveal(file) } else { NSWorkspace.shared.showInFinder(file) }
    }
  }

  /// Asks in the window, without opening the document.
  private func askToForget(_ id: String, in controller: DocumentWindowController) {
    guard let document = recents[id] else { return }
    let state = controller.state
    let isOpen = all.contains { $0.model?.saver.document == document.id }
    state.forgetting = KeptDocument(id: id, name: document.title, detail: "", isOpen: isOpen)
    Task {
      guard let family = try? await engines.keeper.work.family(of: document.id), state.forgetting?.id == id
      else { return }
      state.forgetting?.otherWork = max(family.count - 1, 0)
    }
  }

  /// Waits until windows that were closed have saved their work, and the list of recent documents
  /// shows it.
  package func recentsAreUpToDate() async {
    await engines.keeper.everyWindowHasClosed()
    await recents.update()
  }

  // MARK: The end

  var areWriting: Bool { all.contains { $0.model?.isWriting == true } || !stillWriting.isEmpty }

  /// Everybody who can write a file, and how many each of them couldn't write so far.
  var writers: [(model: DocumentModel, failed: Int)] {
    (all.compactMap(\.model) + stillWriting).map { ($0, $0.failedWrites) }
  }

  /// Returns when no file is being written any more, in any window or without one. False if one couldn't be.
  ///
  /// - Parameter writers: As they were when somebody decided to wait, so that nothing is forgotten that fails right then.
  func haveWritten(_ writers: [(model: DocumentModel, failed: Int)]) async -> Bool {
    var isAll = true
    for (model, failed) in writers { if await !model.hasWritten(since: failed) { isAll = false } }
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
      putAway(controller)
    }
    for copy in handedOver where gone.contains(copy.document) { copy.outbox.deleteAll() }
    for controller in all {
      controller.model?.forgot(gone)
      controller.forgot(gone)
    }
    await recents.update()
    if let left { throw left }
  }

  /// The document is gone, and its window is empty. A copy of it that somebody has saved before still arrives.
  private func putAway(_ controller: DocumentWindowController) {
    let model = controller.model
    controller.putAway()
    guard let model, model.isWriting else { return }
    // What couldn't be written would only be said in its last look, which nobody sees any more.
    model.closeSheet()
    stillWriting.append(model)
    Task {
      _ = await model.hasWritten()
      stillWriting.removeAll { $0 === model }
      // There is nothing left to try it again with.
      for said in model.saidNotWritten { say(Notice(said, .problem, isDanger: true)) }
    }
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
    for controller in kept { putAway(controller) }
    // Only which folder it was. Nobody looks into it for this.
    Settled.finished.place = .notAsked
    person.wereForgotten()
    recents.wereForgotten()
    await recents.update()
    // Where nothing was kept of it, the window that shows it has stayed, and so does the file under it.
    if await !isOpen(engines.practice.file) {
      do { try engines.practice.delete() } catch { throw left ?? .partlyForgotten(error, goesOn: false) }
    }
    if let left { throw left }
  }
}

/// The files that no copy may be saved over because of what is open in any window, as it was at one moment.
private struct FilesInUse: Equatable, Sendable {
  struct Open: Equatable, Sendable {
    let url: URL
    /// Nil while its disk hasn't said anything yet.
    let version: FileVersion?
  }

  var open: [Open]
  var originals: [Original]

  /// Waits for the disk of `file`, and never for long for those of the others.
  func have(_ file: URL) -> Bool {
    let version = FileVersion(file)
    let path = file.standardizedFileURL.resolvingSymlinksInPath().path
    return open.contains { open in
      [file.path, path].contains(open.url.path) || version.flatMap { open.version?.isSameFile(as: $0) } == true
    } || Original.isAny(of: originals, file)
  }
}

extension NSWorkspace {
  /// It asks the disk of the file, so that has to have answered somewhere else first.
  @MainActor
  func showInFinder(_ file: URL) {
    Task {
      _ = await FileVersion.now(of: file)
      activateFileViewerSelecting([file])
    }
  }
}

extension Windows: KeeperListening {
  func keptElsewhere() { Task { await recents.update() } }
  func storeWasReplaced() { Task { await recents.update() } }
}
