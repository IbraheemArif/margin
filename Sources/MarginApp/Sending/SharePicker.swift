import AppKit

/// The Mac's list of ways to send a file, and what became of it.
@MainActor
package final class SharePicker: NSObject, @preconcurrency NSSharingServicePickerDelegate,
  NSSharingServiceDelegate
{
  enum Outcome {
    /// To what was chosen, by its name.
    case handedOver(to: String)
    case givenUp
    case failed(any Error)
  }

  package let file: URL
  private let picker: NSSharingServicePicker
  private var finish: ((Outcome) -> Void)?

  /// `finish` is called once.
  init(_ file: URL, finish: @escaping (Outcome) -> Void) {
    self.file = file
    picker = NSSharingServicePicker(items: [file])
    self.finish = finish
    super.init()
    picker.delegate = self
  }

  /// Opens the list under a button.
  func show(at button: NSView) {
    picker.show(
      relativeTo: button.bounds, of: button, preferredEdge: button.isFlipped ? .maxY : .minY)
  }

  private func end(_ outcome: Outcome) {
    let finish = finish
    self.finish = nil
    finish?(outcome)
  }

  package func sharingServicePicker(
    _ picker: NSSharingServicePicker, didChoose service: NSSharingService?
  ) {
    if service == nil { end(.givenUp) }
  }

  package func sharingServicePicker(
    _ picker: NSSharingServicePicker, delegateFor service: NSSharingService
  ) -> (any NSSharingServiceDelegate)? { self }

  package func sharingService(_ service: NSSharingService, didShareItems items: [Any]) {
    end(.handedOver(to: service.title))
  }

  package func sharingService(
    _ service: NSSharingService, didFailToShareItems items: [Any], error: any Error
  ) {
    let isGivenUp = (error as? CocoaError)?.code == .userCancelled
    end(isGivenUp ? .givenUp : .failed(error))
  }
}
