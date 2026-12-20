import Foundation

/// The few things about the windows themselves that are remembered. Tests put another store in its place.
@MainActor
package enum Settled {
  package static var store = UserDefaults.standard

  /// Whether the column of saved things opens by itself beside a form. Whoever closes it doesn't want that.
  package static var opensYours: Bool {
    get { store.object(forKey: "OpensYours") as? Bool ?? true }
    set { store.set(newValue, forKey: "OpensYours") }
  }
}
