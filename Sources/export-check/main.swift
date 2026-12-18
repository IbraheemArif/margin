import CoreGraphics
import Foundation
import MarginCore

// Makes three copies of the sample packet with the same code the window uses, for
// Scripts/verify_export.py to take apart with two other PDF readers.

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
  FileHandle.standardError.write(Data("Use: export-check <sample packet> <folder>\n".utf8))
  exit(64)
}
let source = URL(filePath: arguments[1])
let folder = URL(filePath: arguments[2], directoryHint: .isDirectory)

do {
  var packet = Packet(try SourceFile(opening: source))
  let pages = packet.pages.map(\.id)

  // The private details are on page 1 only, so these two must not have them.
  try packet.save(
    Export.data(for: [packet.pages[1]]), to: folder.appending(path: "extracted.pdf"))
  try packet.remove(pages[0])
  try packet.save(
    Export.data(for: packet.pages), to: folder.appending(path: "page-removed.pdf"))
  packet.undo()

  try packet.add(.ellipse(CGRect(x: 247, y: 302, width: 68, height: 66)), to: pages[0])
  try packet.add(
    .arrow(from: CGPoint(x: 385, y: 299), to: CGPoint(x: 303, y: 324)), to: pages[0])
  try packet.add(.blackout(CGRect(x: 50, y: 91, width: 341, height: 25)), to: pages[0])
  let signature = [(50, 173), (57, 199), (52, 185), (69, 198), (59, 185), (95, 193), (108, 188)]
  try packet.add(.signature(signature.map { CGPoint(x: $0.0, y: $0.1) }), to: pages[1])
  try packet.remove(pages[2])
  try packet.save(Export.data(for: packet.pages), to: folder.appending(path: "blacked-out.pdf"))
} catch {
  FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
  exit(1)
}
