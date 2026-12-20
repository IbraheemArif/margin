import AppKit
import MarginUI
import SwiftUI

/// SwiftUI views that lie over something else in the window.
///
/// A hosting view answers for its whole rectangle, also where nothing can be seen. This one answers
/// only where its views say so, and lets the rest through to the pages.
final class OverlayHost<Content: View>: NSHostingView<OverlayRoot<Content>>, WindowPart {
  private let areas = Areas()
  /// Takes everything, such as a sheet with a veil behind it.
  var takesAll = false
  /// Where the window can be taken hold of, also while this lies over it.
  weak var grip: NSView?
  /// Whether a press here moves the keyboard here. Only small pages have a use for it, and not the buttons among them.
  var takesKeyboard = false
  /// What scrolls and zooms when the pointer is over these views, if they don't themselves.
  weak var scrollsThrough: NSView?

  /// - Parameter onEscape: Escape was pressed here, and nothing here had a use for it. SwiftUI would
  ///   keep that to itself.
  init(_ content: Content, onEscape: (() -> Void)? = nil) {
    super.init(rootView: OverlayRoot(content: content, areas: areas, onEscape: onEscape))
    sizingOptions = []
    safeAreaRegions = []
  }

  @available(*, unavailable)
  required init(rootView: OverlayRoot<Content>) { fatalError("Use init(_:).") }

  @available(*, unavailable)
  @MainActor required dynamic init?(coder: NSCoder) { fatalError("Windows are built in code.") }

  override func hitTest(_ point: NSPoint) -> NSView? {
    guard !isHidden else { return nil }
    if takesAll, let grip, grip.frame.contains(point) { return grip }
    let place = superview.map { convert(point, from: $0) } ?? point
    guard takesAll || areas.all.contains(where: { $0.contains(place) }) else { return nil }
    return super.hitTest(point)
  }

  /// What its views lie over, in the window's points.
  var covered: [CGRect] { areas.all.map { convert($0, to: nil) } }

  override func scrollWheel(with event: NSEvent) {
    if let scrollsThrough { scrollsThrough.scrollWheel(with: event) } else { super.scrollWheel(with: event) }
  }

  override func magnify(with event: NSEvent) {
    if let scrollsThrough { scrollsThrough.magnify(with: event) } else { super.magnify(with: event) }
  }

  override func smartMagnify(with event: NSEvent) {
    if let scrollsThrough {
      scrollsThrough.smartMagnify(with: event)
    } else {
      super.smartMagnify(with: event)
    }
  }

  // MARK: The keyboard

  /// A press on a button leaves the keyboard where it is: in the text being typed, or on the paper.
  /// So nothing has to be given back, and Delete and the arrows go on working on what is selected.
  override var acceptsFirstResponder: Bool {
    let isPressed = (window as? DocumentWindow)?.isPressing == true
    return (takesKeyboard || !isPressed) && super.acceptsFirstResponder
  }

  /// Whether one of its buttons lies there, in the window's points.
  func hasButton(at point: CGPoint) -> Bool {
    let place = convert(point, from: nil)
    return areas.all.contains { $0.contains(place) }
  }

  /// Whether Tab stops here. Buttons are for those who have *Keyboard navigation* on in the settings
  /// of their Mac, as everywhere.
  var isStop: Bool {
    !isHidden
      && (takesKeyboard || NSApplication.shared.isFullKeyboardAccessEnabled && !areas.all.isEmpty)
  }

  // MARK: The window

  override var mouseDownCanMoveWindow: Bool { false }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
    (window as? DocumentWindow)?.isWorkedUnseen == true
  }
}

@MainActor
final class Areas {
  var all: [CGRect] = []
}

struct OverlayRoot<Content: View>: View {
  let content: Content
  let areas: Areas
  let onEscape: (() -> Void)?

  var body: some View {
    // Without anything to do with it, SwiftUI would still take Escape away from a sheet.
    if let onEscape { whole.onExitCommand(perform: onEscape) } else { whole }
  }

  private var whole: some View {
    content
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .coordinateSpace(.named(PressableAreas.space))
      .onPreferenceChange(PressableAreas.self) { [areas] new in
        MainActor.assumeIsolated { areas.all = new }
      }
  }
}
