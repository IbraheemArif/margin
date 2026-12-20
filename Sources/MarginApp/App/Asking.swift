import AppKit
import MarginUI

/// The few things that are asked in an alert of the Mac, because the window can't wait for an answer:
/// it is about to go, and the work in it isn't safe. When all is well, nobody sees one.
@MainActor
enum Asking {
  /// Everything is only in memory, and is gone after quitting.
  static func mayQuitAndLoseAll() -> Bool {
    let words = Words.current.keeping
    return agrees(words.quitLoses, to: words.quit)
  }

  static func mayQuitUnsaved(_ problem: any Error) -> Bool {
    let words = Words.current.keeping
    return agrees(
      Words.Saying(words.quitUnsaved, Notice.reason(for: problem)), to: words.quit)
  }

  static func mayCloseUnsaved(_ problem: any Error) -> Bool {
    let words = Words.current
    return agrees(
      Words.Saying(words.keeping.closeUnsaved, Notice.reason(for: problem)), to: words.general.close)
  }

  /// A name was written on the signature pad, and *Keep* wasn't pressed.
  static func mayLoseInk(isQuitting: Bool) -> Bool {
    let words = Words.current
    return isQuitting
      ? agrees(words.keeping.quitWithInk, to: words.keeping.quit)
      : agrees(words.keeping.closeWithInk, to: words.general.close)
  }

  /// A copy is still on its way into a file, or a document into several.
  static func mayLoseFiles(isQuitting: Bool) -> Bool {
    let words = Words.current
    return isQuitting
      ? agrees(words.keeping.quitWhileWriting, to: words.keeping.quit)
      : agrees(words.keeping.closeWhileWriting, to: words.general.close)
  }

  /// Answers instead of a person, for tests.
  static var answer: ((Words.Saying) -> Bool)?

  private static func agrees(_ saying: Words.Saying, to button: String) -> Bool {
    if let answer { return answer(saying) }
    return alert(saying, button).runModal() == .alertSecondButtonReturn
  }

  static func alert(_ saying: Words.Saying, _ button: String) -> NSAlert {
    let alert = NSAlert()
    alert.messageText = saying.title
    alert.informativeText = saying.detail ?? ""
    // Return does nothing here. Losing work should be pressed on purpose, and Escape goes back.
    alert.addButton(withTitle: Words.current.look.goBack).keyEquivalent = "\u{1B}"
    alert.addButton(withTitle: button)
    return alert
  }
}

/// Saving took longer than anyone should wait for.
struct TooSlow: Error {}

/// Waits until something is saved, but not for ever. Returns what stopped it.
@MainActor
func unsaved(
  within limit: Duration, _ save: @escaping @MainActor () async throws -> Void
) async -> (any Error)? {
  let result = await finished(within: limit) { () -> Result<Void, any Error> in
    do { return .success(try await save()) } catch { return .failure(error) }
  }
  switch result {
  case .success: return nil
  case .failure(let error): return error
  case nil: return TooSlow()
  }
}
