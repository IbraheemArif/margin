import AppKit
import DeskKit
import MarginUI

// Works the real window without anyone at the computer. See `Jobs`, `Pictures`, `SitePictures`,
// `WalkPictures` and `Measures`.
//
//     swift run -c release desk-check pictures <folder>
//     swift run -c release desk-check site <folder with the documents> <folder to write to> [names]
//     swift run -c release desk-check walk <folder>
//     swift run -c release desk-check jobs
//     swift run -c release desk-check measure [marks | camera | zoom | seen]
//     swift run -c release desk-check flight <folder> [a form of one's own]
//     swift run -c release desk-check pinch <folder>
//
// The tests run `keep` as a second process, and kill it while it works.

/// Draws one box after another, and says how many there are whenever the bar says they are kept.
@MainActor
func keepOnWorking(on file: URL, at place: StorePlace) throws {
  let sitting = Sitting(at: place)
  guard sitting.hand.open(file) else { exit(1) }
  let model = sitting.hand.model
  var said = 0
  while true {
    model.add(
      .box(CGRect(x: 100, y: 200, width: 80, height: 40)), to: model.packet.pages[0].id)
    let count = model.packet.pages[0].marks.count
    // Most of them one soon after the other, as someone draws, and now and then a rest.
    sitting.hand.wait(count % 4 == 0 ? 5 : 0.12) { model.saver.standing == .kept }
    if model.saver.standing == .kept, count > said {
      print(count)
      said = count
    }
  }
}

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
  case "site" where arguments.count > 2:
    UsualMac.use()
    let (documents, folder) = (URL(filePath: arguments[1]), URL(filePath: arguments[2]))
    try SitePictures(documents: documents, folder: folder, names: Array(arguments.dropFirst(3))).draw()
  case "walk" where arguments.count == 2: try WalkPictures(folder: URL(filePath: arguments[1])).draw()
  case "jobs":
    let job = Job { print($0) }
    try job.fillForm()
    try job.signAgreement()
    print(job.problems.isEmpty ? "All of it worked." : "\(job.problems.count) things went wrong.")
    if !job.problems.isEmpty { exit(1) }
  case "pinch":
    try ZoomPictures(folder: URL(filePath: arguments.dropFirst().first ?? "Pinch")).draw()
  case "flight":
    var pictures = try CameraPictures(folder: URL(filePath: arguments.dropFirst().first ?? "Flight"))
    pictures.paper = arguments.dropFirst(2).first.map { URL(filePath: $0) }
    try pictures.draw()
  case "measure" where arguments.dropFirst().first == "camera": try CameraMeasures().run()
  case "measure" where arguments.dropFirst().first == "zoom":
    var zoom = ZoomMeasures()
    let asked = arguments.dropFirst(2)
    zoom.paper = asked.first { $0.hasSuffix(".pdf") }.map { URL(filePath: $0) }
    zoom.isLong = asked.contains("long")
    zoom.isLarge = asked.contains("large")
    zoom.isDark = asked.contains("dark")
    zoom.only = asked.filter { !$0.hasSuffix(".pdf") && !["long", "large", "dark"].contains($0) }
    try zoom.run()
  case "measure" where arguments.dropFirst().first == "seen": try SeenMeasures(Array(arguments.dropFirst(2))).run()
  case "measure": try Measures().run(arguments.dropFirst().first)
  case "keep":
    guard arguments.count == 4 else { exit(64) }
    let place = StorePlace(in: URL(filePath: arguments[1]), key: arguments[2])
    try keepOnWorking(on: URL(filePath: arguments[3]), at: place)
  default:
    FileHandle.standardError.write(
      Data(
        "Use: desk-check pictures <folder> | site <documents> <folder> | walk <folder> | jobs | measure | flight <folder>\n"
          .utf8))
    exit(64)
  }
}

do { try MainActor.assumeIsolated { try run() } } catch {
  FileHandle.standardError.write(Data("It didn’t work: \(error)\n".utf8))
  exit(1)
}
