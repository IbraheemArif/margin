import CoreGraphics
import Foundation
import MarginCore
import PDFKit

// Makes both kinds of copy of every PDF in a folder and has the app's last look read them back.
// Use: swift run -c release export-check --try <folder>
//
// Each copy is right, so whatever the last look says against one is a mistake of one of the two.
// It names files in what it prints, so don't paste that anywhere if they are private.

func tryAll(in folder: URL) {
  let files = FileManager.default.enumerator(
    at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
  var (tried, refused, stopped) = (0, 0, 0)
  while let file = files?.nextObject() as? URL {
    guard file.pathExtension.lowercased() == "pdf" else { continue }
    autoreleasepool {
      guard let source = try? SourceFile(opening: file) else {
        refused += 1
        return
      }
      tried += 1
      for isBlackedOut in [false, true] {
        do {
          try roundTrip(source, isBlackedOut: isBlackedOut)
        } catch {
          stopped += 1
          let kind = isBlackedOut ? "blacked out" : "ordinary"
          let findings = (error as? CopyMismatch).map { "\($0.findings)" } ?? "\(error)"
          print("\(file.lastPathComponent), \(kind): \(findings)")
        }
      }
    }
  }
  print("\(tried) files tried, \(refused) not opened, \(stopped) copies stopped.")
}

private func roundTrip(_ source: SourceFile, isBlackedOut: Bool) throws {
  var packet = Packet(source)
  // A few pages say as much as all of them.
  if packet.pages.count > 5 { try packet.takeOut(packet.pages.dropFirst(5).map(\.id)) }
  let page = packet.pages[0]
  let area = CGRect(
    x: page.size.width * 0.3, y: page.size.height * 0.6, width: page.size.width * 0.3,
    height: max(page.size.height * 0.03, 1))
  if isBlackedOut {
    // In the file's own coordinates, which is where PDFKit looks for text.
    let inFile = area.applying(page.fromFile.inverted())
    let text = source.withPage(0) { $0.selection(for: inFile)?.string } ?? nil
    try packet.add(.blackout(area, text: text), to: page.id)
  }
  let strokes = [(0.0, 0.1), (0.3, 0.9), (0.5, 0.2), (1, 0.6)]
    .map { Signature.Point(x: $0.0 * 100, y: $0.1 * 30, width: 2) }
  if page.size.width > 200, page.size.height > 200, let name = Signature([strokes]) {
    try packet.add(
      .signature(name, on: CGPoint(x: page.size.width / 2, y: 60), height: 24), to: page.id)
  }
  let copy = try Export.data(for: packet.pages)
  _ = try LastLook.report(on: copy, for: LastLook.Request(pages: packet.pages, hidden: Hidden(in: packet)))
}
