import AppKit
import DeskKit
import MarginUI

// Works the real window without anyone at the computer. See `Jobs`, `Pictures` and `Measures`.
//
//     swift run -c release desk-check pictures <folder>
//     swift run -c release desk-check jobs
//     swift run -c release desk-check measure

@MainActor
func run() throws {
  setvbuf(stdout, nil, _IOLBF, 0)
  var arguments = Array(CommandLine.arguments.dropFirst())
  // Text is drawn without added weight. The app keeps that in its own settings, and a tool should
  // leave none behind, so it starts itself again with the setting as an argument.
  let smoothing = "-AppleFontSmoothing"
  guard let place = arguments.firstIndex(of: smoothing) else {
    guard let tool = Bundle.main.executablePath else { return }
    var all = (CommandLine.arguments + [smoothing, "0"]).map { strdup($0) } + [nil]
    execv(tool, &all)
    return
  }
  arguments.removeSubrange(place..<min(place + 2, arguments.count))
  Theme.prepare()
  switch arguments.first {
  case "pictures":
    let folder = URL(filePath: arguments.dropFirst().first ?? "Pictures")
    try Pictures(folder: folder, names: Array(arguments.dropFirst(2))).draw()
  case "jobs":
    let job = Job { print($0) }
    try job.fillForm()
    try job.signAgreement()
    print(job.problems.isEmpty ? "All of it worked." : "\(job.problems.count) things went wrong.")
    if !job.problems.isEmpty { exit(1) }
  case "measure": try Measures().run()
  default:
    FileHandle.standardError.write(
      Data("Use: desk-check pictures <folder> | jobs | measure\n".utf8))
    exit(64)
  }
}

do { try MainActor.assumeIsolated { try run() } } catch {
  FileHandle.standardError.write(Data("It didn’t work: \(error)\n".utf8))
  exit(1)
}
