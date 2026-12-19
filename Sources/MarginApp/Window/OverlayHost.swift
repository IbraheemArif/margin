import AppKit
import MarginUI
import SwiftUI

/// SwiftUI views that lie over something else in the window.
///
/// A hosting view answers for its whole rectangle, also where nothing can be seen. This one answers
/// only where its views say so, and lets the rest through to the pages.
final class OverlayHost<Content: View>: NSHostingView<OverlayRoot<Content>>, LeavesTyping {
  private let areas = Areas()
  var isBesideTyping = false
  /// Takes everything, such as a sheet with a veil behind it.
  var takesAll = false
  /// What scrolls and zooms when the pointer is over these views, if they don't themselves.
  weak var scrollsThrough: NSView?

  init(_ content: Content) {
    super.init(rootView: OverlayRoot(content: content, areas: areas))
    sizingOptions = []
    safeAreaRegions = []
  }

  @available(*, unavailable)
  required init(rootView: OverlayRoot<Content>) { fatalError("Use init(_:).") }

  @available(*, unavailable)
  @MainActor required dynamic init?(coder: NSCoder) { fatalError("Windows are built in code.") }

  override func hitTest(_ point: NSPoint) -> NSView? {
    guard !isHidden else { return nil }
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

  override var mouseDownCanMoveWindow: Bool { false }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
    (window as? DocumentWindow)?.isWorkedUnseen == true
  }
}

/// Something that can be pressed while someone types on the page, without an end to the typing: the
/// notes that belong to the blank, and the options for the text.
@MainActor
protocol LeavesTyping {
  var isBesideTyping: Bool { get }
}

@MainActor
final class Areas {
  var all: [CGRect] = []
}

struct OverlayRoot<Content: View>: View {
  let content: Content
  let areas: Areas

  var body: some View {
    content
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .coordinateSpace(.named(PressableAreas.space))
      .onPreferenceChange(PressableAreas.self) { [areas] new in
        MainActor.assumeIsolated { areas.all = new }
      }
  }
}
