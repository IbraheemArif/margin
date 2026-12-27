import AppKit
import SwiftUI

/// What someone can ask for, apart from dragging the size to where it looks right.
public enum ZoomChoice: Equatable, Sendable {
  /// These go with the window from then on. `window` is the size that a document has by itself.
  case window, width, page
  case size(Double)
  case larger, smaller
}

/// The size of the pages, for what shows it and for whoever changes it with the hand.
///
/// While the pages change their size it is another one in every picture. A binding is asked as soon as it is made, so
/// whoever makes one is made again each time, and here that would be all of the bar. This is only asked by what shows the
/// number.
public struct SizeOfPages {
  let get: @MainActor () -> Double
  let set: @MainActor (Double) -> Void

  public init(get: @escaping @MainActor () -> Double, set: @escaping @MainActor (Double) -> Void = { _ in }) {
    (self.get, self.set) = (get, set)
  }

  /// One that stays.
  public static func constant(_ size: Double) -> SizeOfPages { SizeOfPages(get: { size }) }
}

/// The number itself, and nothing else, so that it can follow every picture.
private struct SizeNumber: View {
  let size: SizeOfPages

  var body: some View { Text(ZoomScale.percent(size.get())).fixedSize() }
}

/// What VoiceOver says of it.
private struct SaysSize: ViewModifier {
  let size: SizeOfPages

  func body(content: Content) -> some View { content.accessibilityValue(ZoomScale.percent(size.get())) }
}

/// The zoom in the bar. A click opens sizes, a drag changes it smoothly, and a number can be typed.
public struct ZoomControl: View {
  private let size: SizeOfPages
  private let fitted: @MainActor () -> ZoomChoice?
  private let onChoose: (ZoomChoice) -> Void
  private let onDragged: () -> Void
  private let onTyped: () -> Void

  @Themed private var theme
  @Environment(\.controlPose) private var pose
  @State private var isHovered = false
  /// The size when a drag began, and how far the pointer had gone by then.
  @State private var dragStart: (zoom: Double, way: CGFloat)?
  @State private var typed: String?
  @State private var menu = MenuAnchor()
  @FocusState private var focus: Focus?

  private enum Focus: Hashable {
    case control, field
  }

  /// - Parameters:
  ///   - zoom: It is only set while someone drags the number. Whoever calls that off leaves it as it is from then on.
  ///   - onDragged: The number was let go.
  public init(
    zoom: SizeOfPages, fitted: @escaping @MainActor () -> ZoomChoice? = { nil },
    onChoose: @escaping (ZoomChoice) -> Void, onDragged: @escaping () -> Void = {}, onTyped: @escaping () -> Void = {}
  ) {
    size = zoom
    self.fitted = fitted
    self.onChoose = onChoose
    self.onDragged = onDragged
    self.onTyped = onTyped
  }

  public var body: some View {
    let words = Words.current.bar
    let shape = RoundedRectangle.rounded(Corner.small)
    let isBusy = dragStart != nil || typed != nil
    // It lies over its room and doesn't make it, so that nothing beside it is laid out again when it is another one.
    Color.clear.frame(width: 54 * theme.textScale, height: 30).overlay {
      if typed != nil {
        field
      } else {
        SizeNumber(size: size).foregroundStyle((isBusy || isHovered ? theme.text : theme.soft).color)
      }
    }
    .font(.system(size: 12.5 * theme.textScale).monospacedDigit())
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
    .modifier(SaysSize(size: size))
    .accessibilityAddTraits(.isButton)
    .accessibilityAction { showMenu() }
    .accessibilityAdjustableAction { onChoose($0 == .increment ? .larger : .smaller) }
    .accessibilityAction(named: words.typeNumber) { startTyping(nil) }
  }

  private var field: some View {
    // Once it is left, the field still hands over what stood in it, which would open it again.
    TextField("", text: Binding(get: { typed ?? "" }, set: { if typed != nil { typed = $0 } }))
      .textFieldStyle(.plain)
      .multilineTextAlignment(.center)
      .foregroundStyle(theme.text.color)
      .tint(Palette.sage.color)
      .focused($focus, equals: .field)
      .onSubmit {
        finishTyping()
        onTyped()
      }
      .onExitCommand {
        typed = nil
        onTyped()
      }
      .accessibilityLabel(Words.current.bar.zoom)
  }

  private var drag: some Gesture {
    DragGesture(minimumDistance: 0)
      .onChanged { value in
        // Small shakes during a click are not a drag.
        if dragStart == nil, abs(value.translation.width) > 8 {
          dragStart = (size.get(), value.translation.width)
          NSCursor.resizeLeftRight.push()
        }
        if let dragStart {
          size.set(ZoomScale.dragged(from: dragStart.zoom, by: value.translation.width - dragStart.way))
        }
      }
      .onEnded { value in
        if dragStart != nil {
          dragStart = nil
          NSCursor.pop()
          onDragged()
        } else if let size = menu.view?.bounds.size,
          CGRect(origin: .zero, size: size).insetBy(dx: -1, dy: -1).contains(value.location)
        {
          // Whoever lets go somewhere else has thought better of it.
          showMenu()
        }
      }
  }

  private func press(_ key: KeyPress) -> KeyPress.Result {
    guard typed == nil else { return .ignored }
    switch key.key {
    case .upArrow, .rightArrow: onChoose(.larger)
    case .downArrow, .leftArrow: onChoose(.smaller)
    case .space, .return: showMenu()
    default:
      guard key.modifiers.isEmpty, let digit = key.characters.first, digit.isNumber else { return .ignored }
      startTyping(String(digit))
    }
    return .handled
  }

  private func startTyping(_ text: String?) {
    typed = text ?? String(Int((size.get() * 100).rounded()))
    DispatchQueue.main.async {
      // The keyboard may be anywhere in the window, and SwiftUI moves it only within a view that has it.
      guard let view = menu.view, let window = view.window, let field = view.fieldOver else { return }
      window.makeFirstResponder(field)
      guard text != nil, let editor = field.currentEditor() else { return }
      // A field selects everything when it gets the keyboard. The next digit would then replace the first one.
      editor.selectedRange = NSRange(location: editor.string.utf16.count, length: 0)
    }
  }

  private func finishTyping() {
    if let typed, let value = ZoomScale.typed(typed) { onChoose(.size(value)) }
    typed = nil
  }

  private func showMenu() {
    let words = Words.current.bar
    var items: [MenuAnchor.Item] = [
      .choice(words.fitWidth, isOn: fitted() == .width) { onChoose(.width) },
      .choice(words.fitPage, isOn: fitted() == .page) { onChoose(.page) },
      .choice(words.actualSize, isOn: false) { onChoose(.size(1)) },
      .divider,
    ]
    let zoom = size.get()
    items += ZoomScale.steps.filter { (0.5...4).contains($0) }.map { step in
      .choice(ZoomScale.percent(step), isOn: fitted() == nil && abs(step - zoom) < 0.005) { onChoose(.size(step)) }
    }
    items += [.divider, .choice(words.typeNumber, isOn: false) { startTyping(nil) }]
    let start = ProcessInfo.processInfo.systemUptime
    menu.show(items)
    // The menu opens with the first click, and the second one of a double click only closes it.
    let seconds = ProcessInfo.processInfo.systemUptime - start
    if menu.isClicked(), Self.isDouble(after: seconds) { onChoose(.window) }
  }
}

extension ZoomControl {
  static func isDouble(after seconds: TimeInterval) -> Bool { seconds < NSEvent.doubleClickInterval }
}

/// Opens a real menu under a SwiftUI view. SwiftUI's own menu can't share its view with a drag.
@MainActor
final class MenuAnchor {
  enum Item {
    case choice(String, isOn: Bool, () -> Void)
    case list(String, [Item])
    /// Says something, and can't be chosen.
    case note(String)
    case divider
  }

  weak var view: NSView?
  /// Takes the list instead of a person, for tests.
  static var onShow: (([Item]) -> Void)?

  /// Says for tests what `isClicked` finds out about the real pointer.
  static var onClicked: (() -> Bool)?

  /// Whether a press on the view itself has just closed the menu, and not a key or a choice in it.
  func isClicked() -> Bool {
    if let onClicked = Self.onClicked { return onClicked() }
    guard let view, let window = view.window, Self.onShow == nil,
      let event = NSApp.currentEvent, [.leftMouseDown, .leftMouseUp].contains(event.type)
    else { return false }
    let place = view.convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
    return view.bounds.contains(place)
  }

  func show(_ items: [Item]) {
    guard let view else { return }
    if let onShow = Self.onShow { return onShow(items) }
    let menu = Self.menu(items)
    menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.isFlipped ? view.bounds.maxY + 6 : -6), in: view)
  }

  private var next: [Item] = []

  /// For whoever had to wait for the items. While a menu is open it has a loop of its own, and if a task opened it no
  /// other could go on on the main thread until it is closed, not even one that saves.
  func showFromTask(_ items: [Item]) {
    next = items
    RunLoop.main.perform(inModes: [.common]) { [weak self] in
      MainActor.assumeIsolated {
        guard let self else { return }
        let items = self.next
        self.next = []
        // Somebody may have closed the window meanwhile. The Mac can't open a menu then, and says so with an exception.
        guard self.view?.window?.isVisible == true else { return }
        self.show(items)
      }
    }
  }

  private static func menu(_ items: [Item]) -> NSMenu {
    let menu = NSMenu()
    menu.autoenablesItems = false
    for item in items {
      switch item {
      case .divider: menu.addItem(.separator())
      case .note(let words):
        let entry = NSMenuItem(title: words, action: nil, keyEquivalent: "")
        entry.isEnabled = false
        // A whole sentence would make the menu as wide as the window.
        let lines = lines(of: words)
        if lines.count > 1 {
          entry.attributedTitle = NSAttributedString(
            string: lines.joined(separator: "\n"),
            attributes: [.font: NSFont.menuFont(ofSize: 0), .foregroundColor: NSColor.disabledControlTextColor])
        }
        menu.addItem(entry)
      case .list(let title, let items):
        let entry = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        entry.submenu = Self.menu(items)
        menu.addItem(entry)
      case .choice(let title, let isOn, let action):
        let entry = ActionItem(title: title, action: action)
        entry.state = isOn ? .on : .off
        menu.addItem(entry)
      }
    }
    return menu
  }

  private static func lines(of words: String) -> [String] {
    words.split(separator: " ").reduce(into: [String]()) { lines, word in
      if let last = lines.last, last.count + word.count < 48 {
        lines[lines.count - 1] = last + " " + word
      } else {
        lines.append(String(word))
      }
    }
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

extension NSView {
  /// The first place to type in, among everything in this view.
  public var firstField: NSTextField? { fields.first }

  fileprivate var fields: [NSTextField] {
    subviews.flatMap { view in
      if let field = view as? NSTextField, field.isEditable { [field] } else { view.fields }
    }
  }

  /// The one that SwiftUI put in the same place as this view.
  fileprivate var fieldOver: NSTextField? {
    var host: NSView = self
    while let next = host.superview { host = next }
    return host.fields.first { field in
      let middle = CGPoint(x: field.bounds.midX, y: field.bounds.midY)
      return bounds.contains(convert(middle, from: field))
    }
  }
}
