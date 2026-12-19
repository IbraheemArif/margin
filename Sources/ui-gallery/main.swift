import AppKit
import Foundation
import MarginUI

/// Draws the gallery. Run it in the project folder:
///
///     swift run ui-gallery [--art folder] [--out folder] [name …]
///
/// With names, only pictures whose name contains one of them are drawn.
@MainActor
func drawGallery() throws {
  var art = URL(filePath: "../App design/art")
  var out = URL(filePath: "Gallery")
  var names: [String] = []
  var arguments = CommandLine.arguments.dropFirst()
  while let argument = arguments.popFirst() {
    switch argument {
    case smoothing: _ = arguments.popFirst()
    case "--art": arguments.popFirst().map { art = URL(filePath: $0) }
    case "--out": arguments.popFirst().map { out = URL(filePath: $0) }
    default: names.append(argument)
    }
  }
  Theme.prepare()
  // Uses the window system to draw, but never takes a place in the Dock or the front of the screen.
  NSApplication.shared.setActivationPolicy(.prohibited)
  try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
  let gallery = try Gallery(art: Art(folder: art), snapshot: Snapshot(), out: out, names: names)
  try gallery.draw()
}

/// Text in the app is drawn without added weight. The app keeps that in its own settings. A tool should leave none
/// behind, so it starts itself again with the setting as an argument.
let smoothing = "-AppleFontSmoothing"
if !CommandLine.arguments.contains(smoothing), let tool = Bundle.main.executablePath {
  var arguments = (CommandLine.arguments + [smoothing, "0"]).map { strdup($0) } + [nil]
  execv(tool, &arguments)
}

do {
  try MainActor.assumeIsolated { try drawGallery() }
} catch {
  FileHandle.standardError.write(Data("The gallery could not be drawn: \(error)\n".utf8))
  exit(1)
}
