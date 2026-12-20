import Foundation

/// The few things about the windows themselves that are remembered. Tests put another store in its place.
@MainActor
package enum Settled {
  package static var store = UserDefaults.standard

  /// Whether a window begins with the pages at its left.
  package static var pagesAreOpen: Bool {
    get { store.object(forKey: "PagesAreOpen") as? Bool ?? true }
    set { store.set(newValue, forKey: "PagesAreOpen") }
  }

  /// Where finished PDFs go.
  package static let finished = FinishedPDFs()
}
