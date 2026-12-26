import AppKit

/// The box of a line in the list of private details, or its words, for VoiceOver. It asks the list for what it says, so it
/// is always true.
final class PrivateLineElement: NSAccessibilityElement {
  /// What it stands for, and what it says.
  @MainActor
  struct Speech {
    let line: PrivateLinesLayout.Line
    let isBox: Bool
    weak var list: PrivateLinesView?

    private var kind: PrivateList.Kind? {
      guard case .kind(let kind) = line else { return nil }
      return list?.layout.sections.first { $0.kind.kind == kind }?.kind
    }
    private var detail: PrivateList.Detail? {
      guard case .detail(let id) = line, let list, list.layout.section(of: id) != nil else { return nil }
      return list.content.detail(id)
    }
    private var tick: PrivateList.Tick { kind?.tick ?? detail?.tick ?? .none }
    /// A kind that is always open is only the name of what stands under it.
    private var isHeading: Bool { !isBox && kind.map { !$0.canClose } ?? false }

    var role: NSAccessibility.Role {
      isBox ? .checkBox : isHeading ? NSAccessibility.Role(rawValue: "AXHeading") : .button
    }

    var label: String? {
      let words = Words.current.hiding
      if let kind {
        let name = words.kinds(kind.kind)
        return isBox ? name : words.open(name, kind.places)
      }
      guard let detail else { return nil }
      return isBox ? words.kind(detail.kind) + ", " + detail.words : words.show(detail.words, detail.places)
    }

    /// 2 is a dash, which VoiceOver reads as *mixed*.
    var number: Int? { isBox ? tick == .all ? 1 : tick == .none ? 0 : 2 : nil }

    var value: String? {
      let words = Words.current.hiding
      if let kind { return isHeading ? nil : kind.isOpen ? words.isOpen : words.isClosed }
      return detail.flatMap { detail in detail.current.map { words.part($0, detail.places) } }
    }

    var help: String? {
      let words = Words.current.hiding
      return isBox ? tick == .all ? words.goes : tick == .none ? words.isLeft : words.isPartlyLeft : nil
    }

    var frame: CGRect { list?.frame(of: line, isBox: isBox) ?? .zero }
    var isFocused: Bool { list?.hasKeys(line) ?? false }

    func press() -> Bool {
      guard let list, !isHeading, kind != nil || detail != nil else { return false }
      if isBox { list.tick(line) } else { list.press(line) }
      return true
    }

    /// What else can be done with it: a kind can be the only one that goes.
    var only: String? { isBox ? kind.map { Words.current.hiding.only($0.kind) } : nil }
    func tickOnly() { list?.tick(line, only: true) }

    /// VoiceOver takes the keyboard along, and the list shows the line.
    func focus() {
      guard let list else { return }
      list.window?.makeFirstResponder(list)
      list.go(line)
    }
  }

  private let speech: Speech

  @MainActor
  init(_ line: PrivateLinesLayout.Line, isBox: Bool, in list: PrivateLinesView) {
    speech = Speech(line: line, isBox: isBox, list: list)
    super.init()
    setAccessibilityParent(list)
  }

  /// macOS only ever asks on the main thread, but its headers don't say so.
  private func ask<Value: Sendable>(_ question: @MainActor (Speech) -> Value) -> Value {
    let speech = speech
    return MainActor.assumeIsolated { question(speech) }
  }

  override func accessibilityRole() -> NSAccessibility.Role? { ask { $0.role } }
  override func accessibilityLabel() -> String? { ask { $0.label } }
  override func accessibilityHelp() -> String? { ask { $0.help } }
  override func accessibilityFrame() -> NSRect { ask { $0.frame } }
  override func isAccessibilityEnabled() -> Bool { true }
  override func accessibilityPerformPress() -> Bool { ask { $0.press() } }
  override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
    let speech = speech
    return ask { $0.only }.map { name in
      [
        NSAccessibilityCustomAction(name: name) {
          MainActor.assumeIsolated { speech.tickOnly() }
          return true
        }
      ]
    }
  }
  override func isAccessibilityFocused() -> Bool { ask { $0.isFocused } }
  override func accessibilityValue() -> Any? {
    if let number = ask({ $0.number }) { return number }
    return ask { $0.value }
  }
  override func setAccessibilityFocused(_ isFocused: Bool) { if isFocused { ask { $0.focus() } } }
}
