import CoreGraphics
import Foundation

/// One picture of the screen.
struct SeenMoment {
  /// In milliseconds from when the gesture began.
  var time: Double
  /// Nothing was handed over since the one before, so the screen went on showing that.
  var isSame = false
  /// The app had handed over something newer, and the tool was kept from looking at it.
  var isBlind = false
  /// Which look at the window it shows.
  var look = 0
  var isDown = false
  var fingers: CGFloat = 1
  var seen: CGFloat = 1
  /// Where the place that was under the fingers is, from where they are, in points.
  var slid = CGPoint.zero
  /// How many of the pixels that it needs the picture of the page under the fingers has: where it has the fewest, and all
  /// over it.
  var pixels: CGFloat = 1
  var pixelsAll: CGFloat = 1
  /// The same of the answers on it, for the worst of them.
  var answers: CGFloat?
  /// The same of the worst other page that takes up at least a thirtieth of the desk, all over it.
  var edges: CGFloat?
  var level: SeenNotes.Level?
  /// How far the note that went furthest up or down went since the picture before, in points, and how far the whole
  /// margin went to the side with the edge of the paper.
  var noteWay: CGFloat = 0
  var marginWay: CGFloat = 0
  /// How many notes went anywhere, and how many are much paler or stronger at once.
  var notesMoved = 0
  var notesFaded = 0
  /// How many pictures of the print and of the answers are new ones.
  var newPrint = 0
  var newAnswers = 0
  /// What the main thread did since the picture before, and the longest it was at it without a rest, in milliseconds.
  var main = 0.0
  var stop = 0.0
  /// How often the desk was laid out since then with the fingers down, and without.
  var laidOut = 0
  var laidOutAfter = 0
  /// What the measurement itself took of the main thread.
  var measured = 0.0
  /// Of the detail that there could be, if somebody asked for it.
  var sharp: Double?

  /// What the window says about the paper.
  mutating func read(_ window: SeenWindow, page: Int, under place: CGPoint, most: CGFloat?) {
    let own = window.sheets.first { $0.page == page } ?? window.sheet(at: place)
    for sheet in window.sheets {
      guard let has = window.pixels(of: sheet, most: most) else { continue }
      if sheet.page == own?.page {
        (pixels, pixelsAll) = has
      } else if window.share(of: sheet) > 1 / 30 {
        edges = min(edges ?? 1, has.all)
      }
    }
    answers = own?.answers.map { min($0.pixels, 1) }.min()
  }

  /// What is new since the picture before.
  ///
  /// All of the margin goes sideways with the edge of the paper. That is told apart from a note that goes up or down.
  mutating func compare(_ now: SeenWindow, with before: SeenWindow, scale: CGFloat) {
    var (moved, faded): ([CGFloat], [CGFloat]) = ([], [])
    for (id, thing) in now.beside {
      // SwiftUI makes a few more notes than fit the window, and nobody sees those.
      guard let old = before.beside[id], thing.isInView || old.isInView else { continue }
      // It also takes a layer that is over for another text. That didn't come from there.
      guard old.picture == thing.picture || old.frame.size == thing.frame.size else { continue }
      let way = abs(thing.frame.minY - old.frame.minY) / scale
      if way >= 0.5 { moved.append(thing.frame.midY / scale) }
      if thing.isInView, old.isInView { noteWay = max(noteWay, way) }
      marginWay = max(marginWay, abs(thing.frame.minX - old.frame.minX) / scale)
      if abs(thing.strength - old.strength) > 0.08 { faded.append(thing.frame.midY / scale) }
    }
    (notesMoved, notesFaded) = (Self.notes(at: moved), Self.notes(at: faded))
    for sheet in now.sheets where sheet.frame.intersects(now.view) {
      guard let old = before.sheets.first(where: { $0.page == sheet.page }) else { continue }
      newPrint += sheet.drawn.print.subtracting(old.drawn.print).count
      newAnswers += sheet.drawn.answers.subtracting(old.drawn.answers).count
    }
  }

  /// How many notes these pieces belong to. What a note says stands closer together than one note and the next.
  private static func notes(at heights: [CGFloat]) -> Int {
    let sorted = heights.sorted()
    return zip(sorted, sorted.dropFirst()).count { $1 - $0 > 19 } + (sorted.isEmpty ? 0 : 1)
  }

  var line: String {
    func text(_ value: Double, _ digits: Int) -> String { String(format: "%.\(digits)f", value) }
    func part(_ value: CGFloat?) -> String { value.map { text($0 * 100, 0) + "%" } ?? "-" }
    return [
      "\(text(time, 0)) ms", isDown ? "down" : "up", "fingers \(text(fingers, 4))", "seen \(text(seen, 4))",
      "slid \(text(slid.x, 1)) \(text(slid.y, 1))", "pixels \(part(pixels)) all over \(part(pixelsAll))",
      "answers \(part(answers))", "other pages \(part(edges))",
      level.map {
        "notes off \(text($0.worst, 2)) middle \(text($0.middle, 2)) of \($0.count) missing \($0.missing) strength "
          + "\(text($0.palest, 2)) \(text($0.strength, 2))"
      } ?? "no notes", "note went \(text(noteWay, 1)) pt", "margin aside \(text(marginWay, 1)) pt",
      "notes \(notesMoved) moved \(notesFaded) faded", "new print \(newPrint) answers \(newAnswers)",
      "main \(text(main, 1))", "stop \(text(stop, 1))", "laid out \(laidOut) \(laidOutAfter)",
      "measured \(text(measured, 1))", sharp.map { "detail \(text($0, 2))" } ?? "",
      isSame ? "nothing new" : "", isBlind ? "something newer unseen" : "",
    ].filter { !$0.isEmpty }.joined(separator: " | ")
  }
}

/// How much work pieces of it are, in milliseconds.
///
/// While something fades in the margin, SwiftUI asks for the next picture as soon as it has made one. In the window here,
/// which nobody sees, that is 25 to 95 times in the time of one picture of the screen, and all time is gone whatever each
/// of them takes. So when there are that many small pieces, the longest of them stands for all. Whether a window on a
/// screen is asked as often can't be said from here.
enum SeenWork {
  /// Shorter than this is small, and more of them than this in one picture are the same thing again and again.
  private static let (small, most) = (1.0, 10)

  /// Of the pieces in the time of one picture.
  static func worth(_ pieces: [Double]) -> Double {
    let few = pieces.filter { $0 < small }
    guard few.count > most else { return pieces.reduce(0, +) }
    return pieces.filter { $0 >= small }.reduce(0, +) + (few.max() ?? 0)
  }

  /// Of all pieces from a time on.
  static func all(_ pieces: [(at: Double, took: Double)], from start: Double, pace: Double) -> Double {
    Dictionary(grouping: pieces) { Int((($0.at - start) * pace / 1_000).rounded(.down)) }.values
      .reduce(0) { $0 + worth($1.map(\.took)) }
  }
}

/// What a gesture came to.
struct SeenPlay {
  var moments: [SeenMoment]
  /// What the main thread did, piece after piece: when, and for how long.
  var pieces: [(at: Double, took: Double)]
  /// How many pictures the screen shows in a second.
  var pace: Double
  /// When the app was told that the fingers were lifted.
  var liftedAt: Double
  /// What the end of the gesture changed, if somebody drew it.
  var end: SeenEnd.Said?
  /// Whole pictures of the window, for those who want to look, and where the margin begins in each.
  var kept: [SeenFrames.Kept]

  /// What the main thread did in the first 300 ms after the lift.
  var atTheEnd: [(at: Double, took: Double)] {
    pieces.filter { $0.at >= liftedAt - 0.1 && $0.at < liftedAt + SeenEnd.long }
  }
}
