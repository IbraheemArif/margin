import AppKit
import MarginCore
import PDFKit

/// Prints a copy with the Mac's own panel.
///
/// It takes nothing but a copy that has passed the last look. So what is on paper is what would be
/// sent: pages held back aren't printed, and black areas are black.
@MainActor
final class Printing: NSObject {
  private let finish: () -> Void

  /// `finish` is called when the panel is gone, whether or not anything was printed.
  init(finish: @escaping () -> Void = {}) { self.finish = finish }

  /// Everything happens in memory until the pages are handed to macOS.
  ///
  /// - Parameter name: Stands in the list of print jobs, which others can see on a shared printer, and over the panel.
  static func operation(
    for copy: CheckedCopy, named name: CopyName, with settings: NSPrintInfo = .shared
  ) -> NSPrintOperation? {
    guard let document = PDFDocument(data: copy.data), let first = copy.pages.first,
      let info = settings.copy() as? NSPrintInfo
    else { return nil }
    // As the first page lies. The others are turned on the paper by themselves, if they lie
    // another way.
    info.orientation = first.size.width > first.size.height ? .landscape : .portrait
    (info.topMargin, info.bottomMargin, info.leftMargin, info.rightMargin) = (0, 0, 0, 0)
    info.isHorizontallyCentered = true
    info.isVerticallyCentered = true
    // As large as they are, or smaller if the paper is. Nothing is made larger without being asked.
    let operation = document.printOperation(
      for: info, scalingMode: .pageScaleDownToFit, autoRotate: true)
    operation?.jobTitle = name.text
    operation?.printPanel.options = [
      .showsCopies, .showsPageRange, .showsPaperSize, .showsOrientation, .showsScaling,
      .showsPreview,
    ]
    return operation
  }

  func run(_ copy: CheckedCopy, named name: CopyName, in window: NSWindow) {
    guard let operation = Self.operation(for: copy, named: name) else { return finish() }
    operation.runModal(
      for: window, delegate: self, didRun: #selector(didRun(_:success:context:)), contextInfo: nil)
  }

  @objc private func didRun(
    _ operation: NSPrintOperation, success: Bool, context: UnsafeMutableRawPointer?
  ) { finish() }
}
