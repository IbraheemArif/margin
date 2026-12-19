import AppKit
import MarginCore
import MarginUI
import Observation
import PrivateStore
import SwiftUI

/// The person's details, their signatures, and what is kept on this Mac.
@MainActor
package final class SettingsWindow {
  private let engines: Engines
  private let person: Person
  private let windows: Windows
  package let state = SettingsState()
  private var window: NSWindow?

  package init(engines: Engines, person: Person, windows: Windows) {
    self.engines = engines
    self.person = person
    self.windows = windows
  }

  func show() {
    let window = window ?? make()
    self.window = window
    Task { await update() }
    window.makeKeyAndOrderFront(nil)
  }

  package func make() -> NSWindow {
    let window = NSWindow(
      contentRect: CGRect(origin: .zero, size: SettingsView.size),
      styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: true)
    window.title = Words.current.settings.settings
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.appearance = NSAppearance(named: .darkAqua)
    window.backgroundColor = Palette.desk.nsColor
    window.isReleasedWhenClosed = false
    window.isRestorable = false
    window.tabbingMode = .disallowed
    let host = NSHostingView(
      rootView: SettingsPart(
        state: state, person: person, keeper: engines.keeper,
        onForget: { [weak self] in self?.forget($0) }))
    host.safeAreaRegions = []
    host.frame = CGRect(origin: .zero, size: SettingsView.size)
    window.contentView = host
    window.center()
    return window
  }

  /// Reads the list. How a document stands follows for the first few dozen, and nobody has to wait
  /// for a thousand.
  package func update() async {
    let keeper = engines.keeper
    if !keeper.lasts, let problem = keeper.problem {
      // It can be closed in the window, and this is where someone would look for it.
      state.notice = .storeIsClosed(problem) { lostKey in keeper.openStore(lostKey) }
    }
    guard let all = try? await engines.keeper.work.documents() else { return }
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

  package func forget(_ id: String?) {
    Task {
      do {
        if let id {
          if let document = DocumentID(id) { try await windows.forget(document) }
        } else {
          try await windows.forgetEverything()
          Traces.remove()
        }
        state.notice = nil
      } catch { return state.notice = .notForgotten(error) }
      await update()
    }
  }
}

@MainActor
@Observable
package final class SettingsState {
  package var section = SettingsSection.details
  package internal(set) var documents: [KeptDocument] = []
  var isSigning = false
  var notice: Notice?
}

private struct SettingsPart: View {
  @Bindable var state: SettingsState
  let person: Person
  let keeper: Keeper
  let onForget: (String?) -> Void
  @Themed private var theme

  var body: some View {
    ZStack {
      SettingsView(
        section: $state.section, fields: fields,
        signatures: person.signatures.map {
          KeptSignature(id: $0.id.uuidString, strokes: $0.strokes)
        },
        documents: state.documents, lastsAfterQuitting: keeper.lasts,
        onNewSignature: { state.isSigning = true },
        onDeleteSignature: { if let id = UUID(uuidString: $0) { person.delete(id) } },
        onForget: { onForget($0) }, onForgetEverything: { onForget(nil) })
      if state.isSigning {
        Veil { state.isSigning = false }.transition(.opacity)
        SignaturePad(onKeep: {
          person.add($0)
          state.isSigning = false
        }) {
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

  private var fields: Binding<[DetailField]> {
    Binding {
      DetailField.standard(
        Dictionary(uniqueKeysWithValues: person.details.map { ($0.key.rawValue, $0.value) }))
    } set: { new in
      person.set(
        Dictionary(
          uniqueKeysWithValues: new.compactMap { field in
            DetailKind(rawValue: field.id).map { ($0, field.value) }
          }))
    }
  }
}
