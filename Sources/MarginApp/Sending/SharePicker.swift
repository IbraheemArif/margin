import AppKit

/// The Mac's list of ways to send a file, and what became of it.
@MainActor
final class SharePicker: NSObject, @preconcurrency NSSharingServicePickerDelegate,
  NSSharingServiceDelegate
{
  private let picker: NSSharingServicePicker
  private let finish: (Bool) -> Void

  /// `finish` says whether the file was handed over. It is called once.
  init(_ file: URL, finish: @escaping (Bool) -> Void) {
    picker = NSSharingServicePicker(items: [file])
    self.finish = finish
    super.init()
    picker.delegate = self
  }

  func show(at place: CGRect, in view: NSView) {
    picker.show(relativeTo: place, of: view, preferredEdge: .maxY)
  }

  /// The place of a button that is drawn by SwiftUI.
  func place(of name: String, in view: NSView) -> CGRect? {
    guard let window = view.window, let button = Self.button(name, in: view) else { return nil }
    let frame = view.convert(window.convertFromScreen(button.accessibilityFrame()), from: nil)
    return frame.isEmpty ? nil : frame
  }

  private static func button(_ name: String, in element: Any) -> (any NSAccessibilityProtocol)? {
    guard let element = element as? any NSAccessibilityProtocol else { return nil }
    if element.accessibilityRole() == .button,
      element.accessibilityLabel() == name || element.accessibilityTitle() == name
    {
      return element
    }
    for child in element.accessibilityChildren() ?? [] {
      if let found = button(name, in: child) { return found }
    }
    return nil
  }

  func sharingServicePicker(
    _ picker: NSSharingServicePicker, didChoose service: NSSharingService?
  ) {
    if service == nil { finish(false) }
  }

  func sharingServicePicker(
    _ picker: NSSharingServicePicker, delegateFor service: NSSharingService
  ) -> (any NSSharingServiceDelegate)? { self }

  func sharingService(_ service: NSSharingService, didShareItems items: [Any]) { finish(true) }

  func sharingService(
    _ service: NSSharingService, didFailToShareItems items: [Any], error: any Error
  ) { finish(false) }
}
