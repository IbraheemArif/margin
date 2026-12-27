import AppKit
import SwiftUI

/// Whether Tab goes to buttons on this Mac, which is *Keyboard navigation* in its settings.
///
/// macOS tells nobody when that is changed. It is asked again when the app comes to the front, as after a visit to the
/// settings, and before a press on Tab is answered.
@MainActor
@Observable
public final class KeyboardNavigation {
  public static let shared = KeyboardNavigation()
  /// Says it instead of the Mac, for tests.
  package static var said: Bool?
  private static var answer: Bool { said ?? NSApplication.shared.isFullKeyboardAccessEnabled }

  public private(set) var isOn = answer
  @ObservationIgnored private var watch: (any NSObjectProtocol)?

  private init() {
    watch = NotificationCenter.default.addObserver(
      forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { _ = self?.ask() }
    }
  }

  /// Returns whether it is another answer than the last time.
  @discardableResult
  public func ask() -> Bool {
    guard isOn != Self.answer else { return false }
    isOn = Self.answer
    return true
  }
}

/// Of a button on a note, which comes and goes with the paper beside it.
///
/// SwiftUI gives every button a view of the Mac's that stands for it in the loop of the Tab key, also where Tab goes to no
/// button. Whenever one of those came or went, much of what is drawn around it was made ready for the window server again,
/// which took longer than there is for a picture of the screen.
private struct OnlyForTab: ViewModifier {
  func body(content: Content) -> some View {
    if KeyboardNavigation.shared.isOn { content } else { content.focusable(false) }
  }
}

extension View {
  /// Leaves a button out of the loop of the Tab key as long as Tab goes to no button on this Mac.
  func onlyForTab() -> some View { modifier(OnlyForTab()) }
}
