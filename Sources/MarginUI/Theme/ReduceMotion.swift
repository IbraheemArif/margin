import AppKit

/// Whether somebody asked their Mac for less movement. What moves layers asks here. Views ask their `Theme`, which has it
/// from SwiftUI, so that they are drawn again when it changes, and goes by what is `said` here as well.
@MainActor
public enum ReduceMotion {
  /// What a test says instead of the Mac, so that it is about the same thing wherever it runs.
  package static var said: Bool?

  public static var isOn: Bool { said ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
}
