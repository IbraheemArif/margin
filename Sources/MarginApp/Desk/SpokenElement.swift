import AppKit

/// What VoiceOver can be told about something, and asked to do with it.
///
/// Each answer is worked out when it is asked for, so none can be out of date.
@MainActor
struct Speech {
  var role: () -> NSAccessibility.Role
  var label: () -> String?
  var frame: () -> CGRect
  var value: () -> Any? = { nil }
  var help: () -> String? = { nil }
  var children: () -> [NSAccessibilityElement] = { [] }
  var isFocused: () -> Bool = { false }
  var focus: () -> Void = {}
  var press: () -> Bool = { false }
  var setText: ((String) -> Void)?
  var delete: (() -> Bool)?
  var actions: () -> [(name: String, perform: () -> Void)] = { [] }
}

/// Something on the desk that isn't a view.
final class SpokenElement: NSAccessibilityElement {
  private let speech: Speech
  private weak var container: AnyObject?

  @MainActor
  init(_ speech: Speech, in container: AnyObject?) {
    self.speech = speech
    self.container = container
    super.init()
  }

  /// macOS only ever asks on the main thread, but its headers don't say so.
  private func ask<Value>(_ question: @MainActor (Speech) -> Value) -> Value {
    let speech = speech
    return MainActor.assumeIsolated { Carried(value: question(speech)) }.value
  }

  private struct Carried<Value>: @unchecked Sendable {
    let value: Value
  }

  override func accessibilityParent() -> Any? { container }
  override func accessibilityRole() -> NSAccessibility.Role? { ask { $0.role() } }
  override func accessibilityLabel() -> String? { ask { $0.label() } }
  override func accessibilityFrame() -> NSRect { ask { $0.frame() } }
  override func accessibilityValue() -> Any? { ask { $0.value() } }
  override func accessibilityHelp() -> String? { ask { $0.help() } }
  override func accessibilityChildren() -> [Any]? { ask { $0.children() } }
  override func isAccessibilityFocused() -> Bool { ask { $0.isFocused() } }
  override func isAccessibilitySelected() -> Bool { ask { $0.isFocused() } }
  override func accessibilityPerformPress() -> Bool { ask { $0.press() } }
  override func accessibilityPerformDelete() -> Bool { ask { $0.delete?() ?? false } }

  override func setAccessibilityFocused(_ isFocused: Bool) {
    if isFocused { ask { $0.focus() } }
  }

  override func setAccessibilityValue(_ value: Any?) {
    guard let text = value as? String else { return }
    ask { $0.setText?(text) }
  }

  override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
    ask { speech in
      speech.actions().map { action in
        NSAccessibilityCustomAction(name: action.name) {
          action.perform()
          return true
        }
      }
    }
  }
}
