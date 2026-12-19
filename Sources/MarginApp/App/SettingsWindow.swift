import AppKit
import MarginCore
import MarginUI
import Observation
import SwiftUI

/// The person's details, their signatures, and what is kept on this Mac.
@MainActor
package final class SettingsWindow {
  private let engines: Engines
  private let person: Person
  private let onForget: (ContentDigest?) -> Void
  package let state = SettingsState()
  private var window: NSWindow?

  package init(engines: Engines, person: Person, onForget: @escaping (ContentDigest?) -> Void) {
    self.engines = engines
    self.person = person
    self.onForget = onForget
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
        state: state, person: person, lasts: engines.work.lastsAfterQuitting,
        onForget: { [weak self] in self?.forget($0) }))
    host.safeAreaRegions = []
    host.frame = CGRect(origin: .zero, size: SettingsView.size)
    window.contentView = host
    window.center()
    return window
  }

  package func update() async {
    let kept = (try? await engines.work.documents()) ?? []
    state.documents = kept.map {
      KeptDocument(id: $0.digest.hex, name: $0.name, detail: Windows.status(of: $0))
    }
  }

  package func forget(_ id: String?) {
    Task {
      if let digest = id.flatMap(ContentDigest.init(hex:)) {
        try? await engines.work.forget(digest)
        onForget(digest)
      } else {
        onForget(nil)
        try? await engines.work.forgetEverything()
        NSDocumentController.shared.clearRecentDocuments(nil)
        await person.load()
      }
      await update()
    }
  }
}

@MainActor
@Observable
package final class SettingsState {
  package var section = SettingsSection.details
  var documents: [KeptDocument] = []
  var isSigning = false
}

private struct SettingsPart: View {
  @Bindable var state: SettingsState
  let person: Person
  let lasts: Bool
  let onForget: (String?) -> Void
  @Themed private var theme

  var body: some View {
    ZStack {
      SettingsView(
        section: $state.section, fields: fields,
        signatures: person.signatures.map {
          KeptSignature(id: $0.id.uuidString, strokes: $0.strokes)
        },
        documents: state.documents, lastsAfterQuitting: lasts,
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
