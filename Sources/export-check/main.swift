import CoreGraphics
import Foundation
import MarginCore

// Makes copies of the sample packet with the same code the window uses, has the app's own last look
// read each one, and leaves them for Scripts/verify_export.py to take apart with two other PDF
// readers. With --measure or --try it does what is described in those files instead.

func stop(_ message: String, _ code: Int32) -> Never {
  FileHandle.standardError.write(Data((message + "\n").utf8))
  exit(code)
}

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
  stop("Use: export-check <sample packet> | --measure | --try <folder>", 64)
}
let folder = URL(filePath: arguments[2], directoryHint: .isDirectory)

do {
  switch arguments[1] {
  case "--measure": try measure(into: folder)
  case "--try": tryAll(in: folder)
  default: try copySample(URL(filePath: arguments[1]), into: folder)
  }
} catch {
  stop(error.localizedDescription, 1)
}

func copySample(_ source: URL, into folder: URL) throws {
  var packet = Packet(try SourceFile(opening: source))
  let pages = packet.pages.map(\.id)

  func save(_ name: String, _ pages: [Page], searchableWith reader: (any WordReader)? = nil) throws {
    let copy = try Export.data(for: pages, searchableWith: reader)
    let request = LastLook.Request(pages: pages, isSearchable: reader != nil, hidden: Hidden(in: packet))
    let report = try LastLook.report(on: copy, for: request)
    print(
      "\(name): \(report.pages) pages, \(report.bytes / 1000) KB, signed on \(report.signedPages),",
      "\(report.blackAreas) black, words on \(report.searchablePages),",
      "unseen words on \(report.unseenText.map(\.page))")
    try packet.save(copy, to: folder.appending(path: name))
  }

  // The private details are on page 1 only, so these two must not have them.
  try save("extracted.pdf", [packet.pages[1]])
  try packet.takeOut(pages[0])
  try save("page-removed.pdf", packet.pages)
  packet.putBack(pages[0])

  try packet.add(.circle(CGRect(x: 247, y: 302, width: 68, height: 66)), to: pages[0])
  try packet.add(
    .arrow(from: CGPoint(x: 385, y: 299), to: CGPoint(x: 303, y: 324)), to: pages[0])
  try packet.add(
    .blackout(
      CGRect(x: 50, y: 91, width: 341, height: 25), text: "Dispatch 555-0104 MARGIN-PRIVATE-7319"),
    to: pages[0])
  let signature: [(CGFloat, CGFloat)] = [
    (50, 173), (57, 199), (52, 185), (69, 198), (59, 185), (95, 193), (108, 188),
  ]
  let strokes = [signature.map { Signature.Point(x: $0.0, y: $0.1, width: 2) }]
  if let drawn = Signature(strokes, baseline: 173) {
    try packet.add(.signature(drawn, on: CGPoint(x: 49, y: 173), height: 28), to: pages[1])
  }
  try packet.takeOut(pages[2])
  try save("blacked-out.pdf", packet.pages)
  try save("searchable.pdf", packet.pages, searchableWith: SystemReader())
  packet.turn([pages[0]])
  try save("turned.pdf", packet.pages)
}
