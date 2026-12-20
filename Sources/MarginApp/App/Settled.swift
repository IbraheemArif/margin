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

  /// Whether it is asked before work that was done on a PDF earlier is shown, and not just gone on with.
  package static var asksAboutWork: Bool {
    get { store.object(forKey: "AsksAboutWork") as? Bool ?? true }
    set { store.set(newValue, forKey: "AsksAboutWork") }
  }

  /// Where finished PDFs go.
  package static let finished = FinishedPDFs()
}
