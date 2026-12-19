import AppKit
import MarginUI

/// Starts the app.
public enum MarginApplication {
  @MainActor
  public static func run() {
    Theme.prepare()
    let application = NSApplication.shared
    let delegate = AppDelegate(engines: .standIns())
    application.delegate = delegate
    application.mainMenu = MainMenu.make(for: delegate)
    application.run()
    // The application doesn't hold its delegate.
    withExtendedLifetime(delegate) {}
  }
}
