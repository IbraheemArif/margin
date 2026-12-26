import AppKit
import MarginCore
import MarginUI
import Observation
import PrivateStore
import SwiftUI

/// The person's details, their signatures, what is saved on this Mac, and where finished PDFs go.
@MainActor
package final class SettingsWindow: NSObject {
  private let engines: Engines
  private let person: Person
  private let windows: Windows
  package let state = SettingsState()
  private lazy var closing = Closing(state)
  private var window: NSWindow?
  /// The sitting in which it was said that the store doesn't open.
  private var saidIn: Int?
  /// Tools for developers take the panel here, so that none opens.
  package var onPanel: ((NSOpenPanel) -> Void)?
  /// What is chosen in it then. A panel that wasn't shown names the person's own folders.
  package var chosenPlace: URL?
  /// And what is shown in Finder.
  package var onReveal: (URL) -> Void = { NSWorkspace.shared.showInFinder($0) }

  package init(engines: Engines, person: Person, windows: Windows) {
    self.engines = engines
    self.person = person
    self.windows = windows
    super.init()
  }

  /// - Parameter section: The part that someone asked for. Otherwise it is where it was left.
  func show(_ section: SettingsSection? = nil) {
    if let section { state.section = section }
    let window = window ?? make()
    self.window = window
    updateSoon()
    window.makeKeyAndOrderFront(nil)
  }

  private func updateSoon() { Task { await update() } }

  package func make() -> NSWindow {
    let window = NSWindow(
      contentRect: CGRect(origin: .zero, size: SettingsView.size),
      styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
    window.title = Words.current.settings.settings
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.appearance = NSAppearance(named: .darkAqua)
    window.backgroundColor = Palette.desk.nsColor
    window.isReleasedWhenClosed = false
    window.isRestorable = false
    window.tabbingMode = .disallowed
    // A long list can have more room, and nothing gets better by being wider.
    window.contentMinSize = SettingsView.size
    window.contentMaxSize = CGSize(width: SettingsView.size.width, height: SettingsView.highest)
    window.collectionBehavior.insert(.fullScreenNone)
    let host = NSHostingView(
      rootView: SettingsPart(
        state: state, person: person, keeper: engines.keeper,
        onAskToForget: { [weak self] in self?.countOtherWork(of: $0) },
        onForget: { [weak self] in self?.forget($0) },
        onForgetSetAside: { [weak self] in self?.forgetSetAside() }, finishedActions: finishedActions,
        onOpen: { [weak self] in self?.open($0) }, onTryAgain: { [weak self] in self?.tryAgain() }))
    host.sizingOptions = []
    host.safeAreaRegions = []
    host.frame = CGRect(origin: .zero, size: SettingsView.size)
    window.contentView = host
    window.delegate = closing
    window.center()
    // Meanwhile something may have been done in another window.
    NotificationCenter.default.addObserver(
      forName: NSWindow.didBecomeKeyNotification, object: window, queue: nil
    ) { [weak self] _ in MainActor.assumeIsolated { self?.updateSoon() } }
    // Closing it answers with no. The next time nothing is left of what was asked.
    NotificationCenter.default.addObserver(
      forName: NSWindow.willCloseNotification, object: window, queue: nil
    ) { [state] _ in MainActor.assumeIsolated { state.close() } }
    return window
  }

  /// Opens a document of the list with the work on it, or brings its window to the front.
  package func open(_ id: String) {
    Task {
      guard let all = try? await engines.keeper.work.documents(),
        let document = all.first(where: { $0.id.description == id })
      else { return await update() }
      windows.open(document)
    }
  }

  /// Asks once more for what was saved. Whoever does wants to know what comes of it.
  private func tryAgain(_ lostKey: PrivateStore.LostKey = .explain) {
    saidIn = nil
    engines.keeper.openStore(lostKey)
    Task {
      await engines.keeper.isReady(within: .seconds(60))
      await update()
    }
  }

  // MARK: Finished PDFs

  var finishedActions: FinishedActions {
    var actions = FinishedActions()
    actions.show = { [weak self] in
      Task {
        if let folder = await self?.lookForFolder() { self?.onReveal(folder) }
      }
    }
    actions.change = { [weak self] in self?.chooseFolder(isUsed: !Settled.finished.asksEachTime) }
    actions.useFolder = { [weak self] in if !Settled.finished.useKnown() { self?.chooseFolder(isUsed: true) } }
    actions.chooseEachTime = { Settled.finished.chooseEachTime() }
    return actions
  }

  @discardableResult
  private func lookForFolder() async -> URL? {
    let asked = Settled.finished.known
    let folder = await Settled.finished.look()
    // Meanwhile another one was chosen, and that this one is gone says nothing about it.
    if folder == nil, Settled.finished.known != asked { return nil }
    state.folderIsThere = folder != nil
    return folder
  }

  /// - Parameter isUsed: Whether copies go into it at once, or the person goes on choosing each time.
  private func chooseFolder(isUsed: Bool) {
    let panel = FolderPanel.choose(from: FinishedPDFs.documents)
    let use = { [weak self] (answer: NSApplication.ModalResponse) in
      guard answer == .OK, let self, let folder = onPanel == nil ? panel.url : chosenPlace else { return }
      Task {
        do {
          try await Settled.finished.use(folder, isUsed: isUsed)
          (state.folderIsThere, state.notice) = (true, nil)
        } catch {
          state.notice = Notice(Words.Saying(Words.current.finished.notMade, error.localizedDescription))
        }
      }
    }
    if let onPanel {
      onAnswer = use
      return onPanel(panel)
    }
    guard let window, window.attachedSheet == nil else { return }
    panel.beginSheetModal(for: window, completionHandler: use)
  }

  /// What happens with the answer, if `onPanel` took the panel.
  package private(set) var onAnswer: ((NSApplication.ModalResponse) -> Void)?

  /// Reads the list. How a document stands follows for the first few dozen, and nobody has to wait
  /// for a thousand.
  package func update() async {
    let keeper = engines.keeper
    state.asksAboutWork = Settled.asksAboutWork
    Task { await lookForFolder() }
    if !keeper.lasts, let problem = keeper.problem {
      // It can be closed in the other window, and this is where someone would look for it. But whoever
      // closes it here as well has read it.
      if saidIn != state.sitting {
        saidIn = state.sitting
        state.notice = .storeIsClosed(problem) { [weak self] in self?.tryAgain($0) }
      }
    } else if state.notice?.message.id == Notice.store {
      state.notice = nil
    }
    state.hasSetAside = (try? await keeper.work.hasSetAside()) ?? false
    guard let all = try? await keeper.work.documents() else { return }
    let open = Set(windows.all.compactMap { $0.model?.saver.document })
    var list = all.map { document in
      KeptDocument(
        id: document.id.description, name: document.title,
        detail: Recents.status(of: document, nil), isOpen: open.contains(document.id))
    }
    for (index, document) in all.prefix(40).enumerated() {
      let glance = await windows.recents.glance(at: document)
      list[index].detail = Recents.status(of: document, glance)
    }
    state.documents = list
  }

  /// What else goes with a document is only looked up when someone asks about it.
  private func countOtherWork(of id: String) {
    guard let document = DocumentID(id) else { return }
    Task {
      let family = try? await engines.keeper.work.family(of: document)
      guard let index = state.documents.firstIndex(where: { $0.id == id }) else { return }
      state.documents[index].otherWork = max((family?.count ?? 1) - 1, 0)
    }
  }

  /// - Parameter id: Nil for everything.
  package func forget(_ id: String?) {
    delete { [windows, state] in
      guard let id else {
        let left = try await leftover { try await windows.forgetEverything() }
        state.documents = []
        Traces.remove()
        if let left { throw left }
        return
      }
      if let document = DocumentID(id) { try await windows.forget(document) }
    }
  }

  /// Deletes what can't be opened any more, and nothing else.
  package func forgetSetAside() {
    delete { [engines] in try await engines.keeper.work.deleteSetAside() }
  }

  private func delete(_ work: @escaping @MainActor () async throws -> Void) {
    Task {
      do {
        try await work()
        state.notice = nil
      } catch {
        state.notice = .notForgotten(error) { [weak self] in self?.delete(work) }
        // Otherwise everything is as it was.
        guard case .partlyForgotten = error as? StoreProblem else { return }
      }
      await update()
    }
  }
}

/// Asks before ink on the signature pad goes with the window.
private final class Closing: NSObject, NSWindowDelegate {
  private let state: SettingsState

  init(_ state: SettingsState) { self.state = state }

  func windowShouldClose(_ sender: NSWindow) -> Bool { !state.hasInk || Asking.mayLoseInk(isQuitting: false) }
}

@MainActor
@Observable
package final class SettingsState {
  package var section = SettingsSection.details
  package internal(set) var documents: [KeptDocument] = []
  /// Something is there that can't be opened any more.
  package internal(set) var hasSetAside = false
  /// It can be changed elsewhere too, so it is read anew whenever the window is looked at.
  package var asksAboutWork = true {
    didSet { if asksAboutWork != Settled.asksAboutWork { Settled.asksAboutWork = asksAboutWork } }
  }
  /// Whether the folder for finished PDFs was found when somebody last looked.
  package internal(set) var folderIsThere = true
  var isSigning = false
  /// What was written on the signature pad and neither kept nor cleared. It is there again the next time, until the
  /// window closes.
  var padInk: [InkStroke] = []
  var hasInk: Bool { !padInk.isEmpty }
  var notice: Notice?
  /// How often the window was opened. What its views remember is of this one time.
  private(set) var sitting = 0

  func close() {
    isSigning = false
    padInk = []
    sitting += 1
  }
}

struct SettingsPart: View {
  @Bindable var state: SettingsState
  let person: Person
  let keeper: Keeper
  let onAskToForget: (String) -> Void
  let onForget: (String?) -> Void
  let onForgetSetAside: () -> Void
  let finishedActions: FinishedActions
  let onOpen: (String) -> Void
  let onTryAgain: () -> Void
  @Themed private var theme

  var body: some View {
    ZStack {
      SettingsView(
        section: $state.section, fields: Self.fields(of: person),
        signatures: person.signatures.map {
          KeptSignature(id: $0.id.uuidString, strokes: $0.strokes)
        },
        documents: state.documents, hasSetAside: state.hasSetAside, lastsAfterQuitting: keeper.lasts,
        asksAboutWork: $state.asksAboutWork, finished: finished, finishedActions: finishedActions,
        onNewSignature: { state.isSigning = true },
        onDeleteSignature: { if let id = UUID(uuidString: $0) { person.delete(id) } },
        onAskToForget: onAskToForget, onForget: { onForget($0) }, onForgetSetAside: onForgetSetAside,
        onForgetEverything: { onForget(nil) }, onOpen: onOpen, onTryAgain: canTryAgain ? onTryAgain : nil
      )
      .id(state.sitting)
      if state.isSigning {
        Veil { if !state.hasInk { state.isSigning = false } }.transition(.opacity)
        SignaturePad(
          ink: state.padInk, isAnother: !person.signatures.isEmpty, lasts: keeper.lasts,
          most: person.isFull ? Person.mostSignatures : nil,
          onInk: { state.padInk = $0 },
          onKeep: { if person.add($0) { (state.isSigning, state.padInk) = (false, []) } }
        ) {
          state.isSigning = false
        }
        .transition(theme.arrival(y: 8))
      }
    }
    .animation(theme.animation(.slip), value: state.isSigning)
    .marginMessage(state.notice?.message) { _, answer in
      let notice = state.notice
      state.notice = nil
      if let answer { notice?.onAnswer(answer) }
    }
  }

  /// Trying again brings nothing if a newer version is needed, and a lost key asks for more than that.
  private var canTryAgain: Bool {
    switch keeper.problem as? StoreProblem {
    case .keyMissing, .keyDoesNotFit, .madeByNewerVersion: false
    default: true
    }
  }

  private var finished: FinishedPlace {
    switch Settled.finished.place {
    case .notAsked: .notAsked
    case .eachTime: .eachTime
    case .folder(let folder): .folder(name: folder.name, parent: folder.parent, isThere: state.folderIsThere)
    case .eachTimeBeside(let folder):
      .folder(name: folder.name, parent: folder.parent, isThere: state.folderIsThere, isUsed: false)
    }
  }

  static func fields(of person: Person) -> Binding<[DetailField]> {
    Binding {
      // After the first of each kind come the others, such as a second address.
      DetailField.standard(
        withGivenNames: person.every[.givenName]?.count ?? 0, familyNames: person.every[.familyName]?.count ?? 0
      ).flatMap { field -> [DetailField] in
        let values = DetailKind(rawValue: field.id).flatMap { person.every[$0] } ?? []
        return (values.isEmpty ? [""] : values).enumerated().map { index, value in
          var field = field
          field.value = value
          if index > 0 {
            field.id += "#\(index)"
            field.label += " \(index + 1)"
          }
          return field
        }
      }
    } set: { new in
      var every = person.every
      for (kind, fields) in Dictionary(grouping: new, by: { DetailKind(rawValue: String($0.id.prefix { $0 != "#" })) })
      {
        if let kind { every[kind] = fields.map(\.value) }
      }
      person.set(every: every)
    }
  }
}
