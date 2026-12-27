import AppKit

/// Has the Mac itself say whether Reduce Motion is on, until it is let go. What the app moves goes by `ReduceMotion`, which
/// a test can tell. SwiftUI asks the Mac, and then changes more than the app does.
@MainActor
final class MacThatIsStill {
  private let method: Method?
  private let before: IMP?

  init(_ isStill: Bool) {
    let question = #selector(getter: NSWorkspace.accessibilityDisplayShouldReduceMotion)
    method = class_getInstanceMethod(NSWorkspace.self, question)
    before = method.map(method_getImplementation)
    let answer: @convention(block) (AnyObject) -> Bool = { _ in isStill }
    if let method { method_setImplementation(method, imp_implementationWithBlock(answer)) }
    tell()
  }

  func letGo() {
    if let method, let before { method_setImplementation(method, before) }
    tell()
  }

  private func tell() {
    NSWorkspace.shared.notificationCenter.post(
      name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: NSWorkspace.shared)
  }
}
