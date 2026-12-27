import AppKit
import DeskKit
import MarginApp
import MarginCore
import MarginUI

/// What somebody sees while they change the size of the pages: not how long the work takes, as `ZoomMeasures` says, but
/// what each picture of the screen shows. Build it with `-c release`.
///
///     swift run -c release desk-check measure seen [papers] [hand=8 ms real] [60] [large] [dark] [old] [all]
///       [folder=papers of one's own] [a form of one's own.pdf] [table=figures.tsv] [lines] [detail] [frames=row.png]
///     swift run -c release desk-check measure seen compare before.tsv after.tsv [others]
///
/// The same fingers for every version of the app, at times that are always the same, and a picture of the window 120
/// times a second, or 60. Each gesture is done twice: once left alone, which says nearly everything, and once with
/// somebody who draws the window, which says what the end of it changes. `SeenFingers` has the hands, and `old` adds
/// those that were there first. All of them play on the form, and on the other papers only the usual ones unless `all`
/// is said.
///
/// The first table says whether what the owner asked for is met. The numbers are kept with `table`, and `compare` lays
/// two such files beside each other. `lines` says everything about every picture, `detail` measures how much detail the
/// print has, and `frames` keeps some pictures to look at.
@MainActor
struct SeenMeasures {
  private var pace = 120.0
  private var size = Hand.usualSize
  private var only: [String] = []
  private var hands: [String] = []
  private var (saysAll, isDetailed, hasOld, hasAll, isDark) = (false, false, false, false, false)
  private var (frames, table, folder): (URL?, URL?, URL?)
  private var own: [URL] = []
  private var others: [URL] = []
  static let scale: CGFloat = 2
  /// How long it goes on after the app was told that the fingers were lifted, in milliseconds.
  static let after = 700.0
  /// Those that play on every paper.
  private static let usual = ["8 ms even", "8 ms real", "8 ms quick", "8 ms out"]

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
      } else if word == "detail" {
        isDetailed = true
      } else if word == "old" {
        hasOld = true
      } else if word == "all" {
        hasAll = true
      } else if word.hasPrefix("hand=") {
        hands.append(String(word.dropFirst(5)))
      } else if word.hasPrefix("frames=") {
        frames = URL(filePath: String(word.dropFirst(7)))
      } else if word.hasPrefix("table=") {
        table = URL(filePath: String(word.dropFirst(6)))
      } else if word.hasPrefix("folder=") {
        folder = URL(filePath: String(word.dropFirst(7)))
      } else if word.hasSuffix(".pdf") {
        own.append(URL(filePath: word))
      } else if word.hasSuffix(".tsv") {
        others.append(URL(filePath: word))
      } else {
        only.append(word)
      }
    }
  }

  func run() throws {
    if only.first == "compare", others.count == 2 {
      return print(try SeenSummary.compare(others[0], others[1], onlyOthers: only.contains("others")))
    }
    ReduceMotion.said = false
    DeskController.saidPixels = Self.scale
    let files = try SampleFiles()
    defer { files.delete() }
    var all: [SeenFigures] = []
    for paper in SeenPaper.all(files, folder: folder, own: own) where only.isEmpty || only.contains(paper.name) {
      try measure(paper, &all)
      // Whoever stops it half way has what was measured until then.
      if let table { try SeenSummary.file(all, window).write(to: table, atomically: true, encoding: .utf8) }
    }
    print("\n\(Int(pace)) pictures a second, a window of \(window) points. The gates, and whether they are met:\n")
    print(SeenSummary.gates(all))
    print("\n\(SeenSummary.verdict(all))")
    print("\nThe rest of it:\n")
    print(SeenSummary.details(all))
  }

  private var window: String { "\(Int(size.width))x\(Int(size.height))@\(Int(pace))" }

  // MARK: One paper

  private func measure(_ paper: SeenPaper, _ all: inout [SeenFigures]) throws {
    let hand = Hand(engines: paper.engines(), size: size)
    defer { hand.close() }
    standOnQuickest(hand.window)
    guard hand.open(try paper.file()) else { return print("\n\(paper.name): it didn't open") }
    let model = hand.model
    if isDark { hand.choose("Dark Paper") }
    paper.prepare(hand)
    waitUntilStill(hand)
    let pages = model.packet.pages
    let index = min(paper.page, pages.count - 1)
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
    let marks = pages[index].marks.count
    print(
      "\n\(paper.name): \(pages.count) pages, \(blanks) blanks, \(hand.desk.margin.notes.count) notes,",
      "\(marks) marks on page \(index + 1), on a screen with \(hand.window.screen?.maximumFramesPerSecond ?? 0) pictures"
    )
    let layers = SeenLayers(hand.window, hand.desk, scale: Self.scale)
    let played = SeenFingers.all.filter { fingers in
      if !hands.isEmpty { return hands.contains(fingers.name) }
      return hasOld || !fingers.isOld ? hasAll || paper.hasAllHands || Self.usual.contains(fingers.name) : false
    }
    for (number, fingers) in played.enumerated() {
      begin(fingers.start)
      // Asked anew for each, because the pages may be others by then.
      let notes = SeenNotes(hand.desk, layers)
      let stage = SeenStage(
        hand: hand, layers: layers, notes: notes, index: index, place: place, pace: pace, most: paper.most)
      if number == 0 {
        if let level = notes.level(layers.read()) {
          print(
            "  at rest \(level.count) notes are off by up to \(String(format: "%.2f", level.worst)) pt, and",
            "\(level.missing) are missing")
        }
        print(
          "  at rest the main thread is busy for \(String(format: "%.1f", SeenStage.stillness(pace: pace))) ms in 300")
        if isDetailed, let said = stage.whatSoftMeans() { print("  \(said)") }
      }
      let alone = try stage.play(fingers, looks: false)
      begin(fingers.start)
      let seen = try stage.play(
        fingers, looks: true, isDetailed: isDetailed, keeps: frames == nil ? [] : SeenFrames.times(of: fingers))
      let figures = SeenFigures(paper.name, fingers, alone: alone, seen: seen)
      all.append(figures)
      say(paper.name, fingers, alone, seen)
      if let frames {
        try SeenFrames.write(seen.kept, of: fingers, to: frames)
        print("  pictures in \(frames.path)")
      }
    }
  }

  /// What moves by itself in the app goes along with the screen that its window is on. Of several, it is the one that shows
  /// the most pictures, or steps would be missing here that nobody misses there. Nobody sees the window on that one either.
  private func standOnQuickest(_ window: NSWindow) {
    guard let screen = NSScreen.screens.max(by: { $0.maximumFramesPerSecond < $1.maximumFramesPerSecond }) else {
      return
    }
    if window.screen?.maximumFramesPerSecond != screen.maximumFramesPerSecond {
      window.setFrameOrigin(CGPoint(x: screen.frame.minX + 60, y: screen.frame.minY + 60))
    }
    guard Double(screen.maximumFramesPerSecond) < pace else { return }
    print(
      "\n  Careful: this screen shows only \(screen.maximumFramesPerSecond) pictures a second, and \(Int(pace)) are looked at.",
      "What goes along with the screen seems uneven then.")
  }

  /// A document of a thousand pages has much to be read when it was just opened, and nobody measures that here.
  private func waitUntilStill(_ hand: Hand) {
    let start = Date()
    hand.wait(120) { SeenStage.stillness(pace: pace) < 5 }
    let took = Date().timeIntervalSince(start)
    if took > 2 {
      print("\n  (its main thread came to rest \(Int(took.rounded())) s after it was opened and filled in)")
    }
  }

  /// What the end changed, by name, and every picture if somebody wants that.
  private func say(_ paper: String, _ fingers: SeenFingers, _ alone: SeenPlay, _ seen: SeenPlay) {
    if saysAll {
      for (name, play) in [("left alone", alone), ("looked at", seen)] {
        play.moments.forEach { print("  \(paper) | \(fingers.name) | \(name) | \($0.line)") }
      }
    }
    print("  \(fingers.name):")
    let pieces = alone.atTheEnd
    let longest = pieces.sorted { $0.took > $1.took }.prefix(4).map {
      String(format: "%.1f ms at %.0f", $0.took, $0.at - alone.liftedAt)
    }
    if !fingers.goesOn {
      print("    after the lift \(pieces.count) pieces of work, the longest \(longest.joined(separator: ", "))")
    }
    guard let end = seen.end, !fingers.isPress else { return }
    guard let laidOutAt = end.laidOutAt else { return print("    the desk wasn't laid out after the lift") }
    print(
      "    first laid out in the picture \(Int(laidOutAt.rounded())) ms after the lift, at a size",
      String(format: "%+.2f%% from the one before", end.size))
    for change in end.changes { print("      \(change.said)") }
    if !end.atOnce.isEmpty { print("      at once: \(end.atOnce.map(\.said).joined(separator: "; "))") }
    if !end.afterwards.isEmpty { print("      300 ms later: \(end.afterwards.map(\.said).joined(separator: "; "))") }
  }
}
