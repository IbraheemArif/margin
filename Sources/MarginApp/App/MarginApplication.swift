import AppKit
import MarginUI
import PrivateStore

/// Starts the app.
public enum MarginApplication {
  @MainActor
  public static func run() {
    // Before anything else asks for the application, which would make a plain one.
    let application = Application.shared
    Theme.prepare()
    let delegate = AppDelegate(engines: .real(keeper(), practice: practice()))
    application.delegate = delegate
    application.mainMenu = MainMenu.make(for: delegate)
    application.run()
    // The application doesn't hold its delegate.
    withExtendedLifetime(delegate) {}
  }

  /// The store lies in the app's own part of the Mac, with its key in the Keychain. Both go by the
  /// app's identifier, so without one nothing is written anywhere.
  @MainActor
  private static func keeper() -> Keeper {
    let app = Bundle.main
    guard let identifier = app.bundleIdentifier else { return Keeper() }
    let name = app.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
    return Keeper(
      at: .applicationSupportDirectory.appending(path: "\(identifier)/Private"),
      keys: LoginKeychain(service: identifier, label: name ?? identifier))
  }

  /// Beside the store and not in it, because the store reports every file that it doesn't know.
  private static func practice() -> PracticeForm {
    guard let identifier = Bundle.main.bundleIdentifier else { return PracticeForm() }
    return PracticeForm(in: .applicationSupportDirectory.appending(path: "\(identifier)/Practice"))
  }
}
