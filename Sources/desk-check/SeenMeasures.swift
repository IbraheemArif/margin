import AppKit
import DeskKit
import MarginApp
import MarginCore
import MarginUI

/// What somebody sees while they change the size of the pages: not how long the work takes, as `ZoomMeasures` says, but
/// what each picture of the screen shows. Build it with `-c release`.
///
///     swift run -c release desk-check measure seen [60] [large] [papers] [a form of one's own.pdf] [hand=real]
///       [dark] [lines] [frames=row.png]
///
/// The same fingers for every version of the app, at times that are always the same, and a picture of the window 120
/// times a second, or 60. Each gesture is done twice: once with somebody who looks at the window, which says how sharp the
/// print is, and once without, which says all the rest. Of each picture it is written down how sharp the print is, how large the paper is seen and how
/// large the fingers mean it, how far the notes beside it went since the picture before, how many things are others, and
/// what the main thread did meanwhile. `lines` says all of that for every picture, and `frames` keeps some of them to
/// look at. The sizes are pixels of a screen with two of them a point, and points where it says so.
@MainActor
struct SeenMeasures {
  private var pace = 120.0
  private var size = Hand.usualSize
  private var only: [String] = []
  private var hands: [String] = []
  private var saysAll = false
  private var isDark = false
  private var frames: URL?
  private var own: URL?
  static let scale: CGFloat = 2
  /// Less than this much of the detail that there could be is soft.
  static let soft = 0.9
  /// How long it goes on after the app was told that the fingers were lifted, in milliseconds.
  static let after = 900.0

  init(_ asked: [String]) {
    for word in asked {
      if word == "60" {
        pace = 60
      } else if word == "large" {
        size = CGSize(width: 2_560, height: 1_440)
      } else if word == "dark" {
        isDark = true
      } else if word == "lines" {
        saysAll = true
      } else if word.hasPrefix("hand=") {
        hands.append(String(word.dropFirst(5)))
      } else if word.hasPrefix("frames=") {
        frames = URL(filePath: String(word.dropFirst(7)))
      } else if word.hasSuffix(".pdf") {
        own = URL(filePath: word)
      } else {
        only.append(word)
      }
    }
  }

  private struct Paper {
    let name: String
    let engines: @MainActor () -> Engines
    let file: () throws -> URL
    var isForm = false
    var isOwn = false
  }

  func run() throws {
    ReduceMotion.said = false
    DeskController.saidPixels = Self.scale
    let files = try SampleFiles()
    defer { files.delete() }
    var papers = [
      Paper(
        name: "form", engines: { .dense(DenseForm(12)) },
        file: { try files.add(Papers.denseForm(12), named: "Form.pdf") }, isForm: true),
      Paper(name: "print", engines: { .samples() }, file: { try files.add(Papers.report(20), named: "Report.pdf") }),
      Paper(name: "scan", engines: { .samples() }, file: { try files.add(ZoomPapers.scan(3), named: "Scan.pdf") }),
    ]
    if let own {
      let name = own.deletingPathExtension().lastPathComponent
      let copy = {
        let file = files.folder.appending(path: "Own.pdf")
        try FileManager.default.copyItem(at: own, to: file)
        return file
      }
      papers.insert(Paper(name: name, engines: { .reading() }, file: copy, isForm: true, isOwn: true), at: 1)
    }
    var rows: [String] = []
    for paper in papers where only.isEmpty || only.contains(paper.name) || only.contains("own") && paper.isOwn {
      rows += try measure(paper)
    }
    print("\nAll of it, \(Int(pace)) pictures a second, a window of \(Int(size.width)) by \(Int(size.height)) points\n")
    print(SeenSummary.head)
    rows.forEach { print($0) }
  }

  // MARK: One paper

  private func measure(_ paper: Paper) throws -> [String] {
    let hand = Hand(engines: paper.engines(), size: size)
    defer { hand.close() }
    guard hand.open(try paper.file()) else {
      print("\(paper.name): it didn't open")
      return []
    }
    let model = hand.model
    if isDark { hand.choose("Dark Paper") }
    if paper.isForm { fill(hand) }
    let pages = model.packet.pages
    let index = min(1, pages.count - 1)
    func begin(_ size: CGFloat) {
      hand.desk.setZoom(Double(size))
      hand.desk.reveal(pages[index].id, nil, isGentle: false)
      hand.waitUntilSharp()
      hand.settle(0.7)
    }
    begin(1)
    // On the names of the blanks and on the print, a little left of the middle of the paper.
    let place = CGPoint(
      x: hand.onPage(index, 200, 0).x, y: hand.underBar + hand.desk.scrollView.contentView.bounds.height / 2)
    let blanks = pages.reduce(0) { $0 + model.blanks(on: $1.id).count }
    let marks = model.packet.pages[index].marks.count
    print("\n\(paper.name): \(pages.count) pages, \(blanks) blanks, \(marks) marks on the page")
    let stage = SeenStage(
      hand: hand, layers: SeenLayers(hand.window, hand.desk, scale: Self.scale), index: index, place: place, pace: pace)
    if let said = stage.whatSoftMeans() { print("  \(said)") }
    var rows: [String] = []
    for fingers in SeenFingers.all where hands.isEmpty || hands.contains(fingers.name) {
      begin(fingers.start)
      let alone = try stage.play(fingers, looks: false)
      begin(fingers.start)
      let seen = try stage.play(fingers, looks: true, keeps: frames == nil ? [] : SeenFrames.times(of: fingers))
      if saysAll {
        for (name, play) in [("left alone", alone), ("looked at", seen)] {
          play.moments.forEach { print("  \(paper.name) | \(fingers.name) | \(name) | \($0.line)") }
        }
      }
      rows.append(SeenSummary(paper.name, fingers, seen: seen.moments, alone: alone.moments).row)
      if let frames {
        try SeenFrames.write(seen.kept, of: fingers, to: frames)
        print("  pictures in \(frames.path)")
      }
    }
    return rows
  }

  /// Some of the blanks have what belongs there, and the others wait with their notes.
  private func fill(_ hand: Hand) {
    let model = hand.model
    model.choose(.fill)
    hand.wait(90) { model.packet.pages.allSatisfy { !model.blanks(on: $0.id).isEmpty } }
    hand.settle(1)
    for page in model.packet.pages {
      let places = model.blanks(on: page.id).filter { blank in
        model.suggestion(for: blank, at: BlankPlace(page: page.id, blank: blank.id)) != nil
      }.map { BlankPlace(page: page.id, blank: $0.id) }
      for (number, place) in places.enumerated() where number % 2 == 0 { model.useSuggestion(at: place) }
    }
    hand.settle(1)
  }
}

/// One picture of the screen.
struct SeenMoment {
  /// In milliseconds from when the fingers touched down.
  var time: Double
  /// The app was busy when it was due, so the screen went on showing the one before.
  var isSame = false
  /// Which look at the window it shows, counted from 1.
  var look = 0
  var isDown = false
  var fingers: CGFloat = 1
  var seen: CGFloat = 1
  /// Where the place that was under the fingers is, from where they are, in points.
  var slid = CGPoint.zero
  /// Of the detail that there could be. Nil where too little of the paper is seen.
  var sharp: Double?
  /// How many pixels the picture of the page has for each pixel of the screen that it covers.
  var pixels: CGFloat = 1
  /// How far the note that went furthest up or down went since the picture before, in points, and how far the whole
  /// margin went to the side with the edge of the paper.
  var noteWay: CGFloat = 0
  var marginWay: CGFloat = 0
  /// How many notes went anywhere, and how many are much paler or stronger at once.
  var notesMoved = 0
  var notesFaded = 0
  var strength: CGFloat = 1
  /// How many of the pictures on the paper are new ones.
  var redrawn = 0
  /// What the main thread did since the picture before, and the longest it was at it without a rest, in milliseconds.
  var main = 0.0
  var stop = 0.0
  /// How often the desk was laid out since then.
  var laidOut = 0
  /// What the measurement itself took of the main thread.
  var measured = 0.0

  /// The same picture once more.
  var again: SeenMoment {
    var same = SeenMoment(time: time)
    (same.isSame, same.look, same.seen, same.slid, same.pixels, same.strength) = (
      true, look, seen, slid, pixels, strength
    )
    return same
  }

  var changes: Int { max(notesMoved, notesFaded) + redrawn }

  var line: String {
    func text(_ value: Double, _ digits: Int) -> String { String(format: "%.\(digits)f", value) }
    return [
      "\(text(time, 0)) ms", isDown ? "down" : "up", "fingers \(text(fingers, 4))", "seen \(text(seen, 4))",
      "slid \(text(slid.x, 1)) \(text(slid.y, 1))", "sharp \(sharp.map { text($0, 2) } ?? "-")",
      "pixels \(text(pixels, 2))", "note \(text(noteWay, 1)) pt", "margin \(text(marginWay, 1)) pt",
      "notes \(notesMoved) moved \(notesFaded) faded", "strength \(text(strength, 2))",
      "redrawn \(redrawn)", "main \(text(main, 1))", "stop \(text(stop, 1))", "laid out \(laidOut)",
      "measured \(text(measured, 1))",
      isSame ? "the picture before" : "",
    ].joined(separator: " | ")
  }
}

/// What a gesture came to.
struct SeenPlay {
  var moments: [SeenMoment]
  /// Whole pictures of the window, for those who want to look, and where the margin begins in each.
  var kept: [SeenFrames.Kept]
}
