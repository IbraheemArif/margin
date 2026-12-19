import AppKit
import SwiftUI

public enum ZoomFit: Sendable {
  case width, page
}

/// The zoom in the bar. A click opens sizes, a drag changes it smoothly, and a number can be typed.
public struct ZoomControl: View {
  @Binding private var zoom: Double
  private let onFit: (ZoomFit) -> Void

  @Themed private var theme
  @Environment(\.controlPose) private var pose
  @State private var isHovered = false
  @State private var dragStart: Double?
  @State private var typed: String?
  @State private var menu = MenuAnchor()
  @FocusState private var focus: Focus?

  private enum Focus: Hashable {
    case control, field
  }

  public init(zoom: Binding<Double>, onFit: @escaping (ZoomFit) -> Void) {
    _zoom = zoom
    self.onFit = onFit
  }

  public var body: some View {
    let words = Words.current.bar
    let shape = RoundedRectangle(cornerRadius: Corner.small, style: .circular)
    let isBusy = dragStart != nil || typed != nil
    ZStack {
      if typed != nil {
        field
      } else {
        Text(ZoomScale.percent(zoom))
          .foregroundStyle((isBusy || isHovered ? theme.text : theme.soft).color)
      }
    }
    .font(.system(size: 12.5 * theme.textScale).monospacedDigit())
    .frame(width: 54 * theme.textScale, height: 30)
    .background {
      shape.fill(
        isBusy || isHovered || pose.contains(.hovered)
          ? theme.wash(Palette.line, 0.1, on: Palette.bar) : Palette.line.opacity(0).color)
    }
    .background { MenuAnchorView(anchor: menu) }
    .focusRing(focus != nil || pose.contains(.focused), corner: Corner.small, on: .green)
    .hitArea(CGSize(width: 54, height: 30))
    .onHover { isHovered = $0 }
    .gesture(drag, including: typed == nil ? .all : .subviews)
    .animation(theme.animation(.hover), value: isHovered)
    .focusable(typed == nil, interactions: .activate)
    .focused($focus, equals: .control)
    .focusEffectDisabled()
    .onKeyPress(phases: [.down, .repeat], action: press)
    .onChange(of: focus) { old, new in
      if old == .field, new != .field { finishTyping() }
    }
    .help(words.zoomHelp)
    .accessibilityElement(children: typed == nil ? .ignore : .contain)
    .accessibilityLabel(words.zoom)
    .accessibilityValue(ZoomScale.percent(zoom))
    .accessibilityAddTraits(.isButton)
    .accessibilityAction { showMenu() }
    .accessibilityAdjustableAction { direction in
      zoom = ZoomScale.stepped(zoom, up: direction == .increment)
    }
    .accessibilityAction(named: words.typeNumber) { startTyping(nil) }
  }

  private var field: some View {
    TextField("", text: Binding(get: { typed ?? "" }, set: { typed = $0 }))
      .textFieldStyle(.plain)
      .multilineTextAlignment(.center)
      .foregroundStyle(theme.text.color)
      .tint(Palette.sage.color)
      .focused($focus, equals: .field)
      .onSubmit { finishTyping() }
      .onExitCommand { typed = nil }
      .accessibilityLabel(Words.current.bar.zoom)
  }

  private var drag: some Gesture {
    DragGesture(minimumDistance: 0)
      .onChanged { value in
        // Small shakes during a click are not a drag.
        if dragStart == nil, abs(value.translation.width) > 3 {
          dragStart = zoom
          NSCursor.resizeLeftRight.push()
        }
        if let dragStart { zoom = ZoomScale.dragged(from: dragStart, by: value.translation.width) }
      }
      .onEnded { _ in
        if dragStart == nil {
          showMenu()
        } else {
          dragStart = nil
          NSCursor.pop()
        }
      }
  }

  private func press(_ key: KeyPress) -> KeyPress.Result {
    guard typed == nil else { return .ignored }
    switch key.key {
    case .upArrow, .rightArrow: zoom = ZoomScale.stepped(zoom, up: true)
    case .downArrow, .leftArrow: zoom = ZoomScale.stepped(zoom, up: false)
    case .space, .return: showMenu()
    default:
      guard key.modifiers.isEmpty, let digit = key.characters.first, digit.isNumber else { return .ignored }
      startTyping(String(digit))
    }
    return .handled
  }

  private func startTyping(_ text: String?) {
    typed = text ?? String(Int((zoom * 100).rounded()))
    focus = .field
    guard text != nil else { return }
    // A field selects everything when it gets the focus. The next digit would then replace the first one.
    DispatchQueue.main.async {
      let editor = menu.view?.window?.firstResponder as? NSTextView
      editor?.setSelectedRange(NSRange(location: editor?.string.utf16.count ?? 0, length: 0))
    }
  }

  private func finishTyping() {
    if let typed, let value = ZoomScale.typed(typed) { zoom = value }
    typed = nil
  }

  private func showMenu() {
    let words = Words.current.bar
    var items: [MenuAnchor.Item] = [
      .choice(words.fitWidth, isOn: false) { onFit(.width) },
      .choice(words.fitPage, isOn: false) { onFit(.page) },
      .choice(words.actualSize, isOn: false) { zoom = 1 },
      .divider,
    ]
    items += ZoomScale.steps.filter { (0.5...4).contains($0) }.map { step in
      .choice(ZoomScale.percent(step), isOn: abs(step - zoom) < 0.005) { zoom = step }
    }
    items += [.divider, .choice(words.typeNumber, isOn: false) { startTyping(nil) }]
    menu.show(items)
  }
}

/// Opens a real menu under a SwiftUI view. SwiftUI's own menu can't share its view with a drag.
@MainActor
final class MenuAnchor {
  enum Item {
    case choice(String, isOn: Bool, () -> Void)
    case divider
  }

  weak var view: NSView?

  func show(_ items: [Item]) {
    guard let view else { return }
    let menu = NSMenu()
    menu.autoenablesItems = false
    for item in items {
      switch item {
      case .divider: menu.addItem(.separator())
      case .choice(let title, let isOn, let action):
        let entry = ActionItem(title: title, action: action)
        entry.state = isOn ? .on : .off
        menu.addItem(entry)
      }
    }
    menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.isFlipped ? view.bounds.maxY + 6 : -6), in: view)
  }

  private final class ActionItem: NSMenuItem {
    private let perform: () -> Void

    init(title: String, action: @escaping () -> Void) {
      perform = action
      super.init(title: title, action: #selector(choose), keyEquivalent: "")
      target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("Menu items here are never read from a file.") }

    @objc private func choose() { perform() }
  }
}

struct MenuAnchorView: NSViewRepresentable {
  let anchor: MenuAnchor

  func makeNSView(context: Context) -> NSView {
    let view = NSView()
    anchor.view = view
    return view
  }

  func updateNSView(_ view: NSView, context: Context) { anchor.view = view }
}
