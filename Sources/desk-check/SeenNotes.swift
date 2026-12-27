import AppKit
import DeskKit
import MarginApp
import MarginCore
import MarginUI

/// Which note is which among the layers of the margin, and how far each is from where it belongs.
///
/// A note stands level with its blank, or as near as the others let it. So where all of them belong is worked out here
/// from where the blanks are seen in each picture, with the arithmetic of the margin but without its rounding. Where they
/// are comes from their layers. SwiftUI says nothing about those, but the title of a note is a picture as wide as its
/// words, and the same words come only once a page.
@MainActor
struct SeenNotes {
  /// How the notes of one picture stand.
  struct Level {
    /// In points: the one that is furthest from where it belongs, and the one in the middle.
    var worst: CGFloat = 0
    var middle: CGFloat = 0
    /// Of 1: the palest one, and the one in the middle.
    var palest: CGFloat = 1
    var strength: CGFloat = 1
    /// How many were found, and how many should be in view and are nowhere.
    var count = 0
    var missing = 0
  }

  private struct Note {
    var title: String
    var page: Int
    /// The middle of what it is about, as a share of the page from its top.
    var place: CGFloat
    var height: CGFloat
    var start: CGFloat
  }

  private struct Title {
    var size: CGSize
    var words: Set<String>
  }

  private let scale: CGFloat
  private let notes: [Note]
  private let highest: CGFloat
  /// How the pages lie at rest, for those that are too far away to have a layer.
  private let layout: DeskLayout
  private var titles: [Title] = []
  /// From the left of the margin to where the titles begin, in pixels.
  private var left: CGFloat = 0
  /// From the top of a note to its title, in points, for each height that notes have.
  private var over: [CGFloat: CGFloat] = [:]
  /// What the foot of the margin covers, and what lies under the head and fades there.
  private static let (foot, soft): (CGFloat, CGFloat) = (110, 76)

  var isEmpty: Bool { titles.isEmpty }

  /// Learns it at rest, when everything is where the app wants it.
  init(_ desk: DeskController, _ layers: SeenLayers) {
    scale = layers.scale
    layout = desk.currentLayout
    let (width, layout) = (desk.place.marginWidth, layout)
    highest = MarginColumn.highest(under: desk.margin.head, width: width)
    // Those that stay in view with their page, and what somebody wrote, have rules of their own.
    notes = desk.margin.notes.filter { $0.stays == nil && $0.waits }.compactMap { note in
      let y = note.anchor + layout.paperTop
      guard let page = layout.sheets.firstIndex(where: { $0.frame.minY <= y && y <= $0.frame.maxY }) else { return nil }
      let frame = layout.sheets[page].frame
      return Note(
        title: note.title, page: page, place: (y - frame.minY) / frame.height,
        height: MarginColumn.height(of: note, isActive: false, width: width), start: note.start)
    }
    guard !notes.isEmpty else { return }
    learn(layers)
  }

  private mutating func learn(_ layers: SeenLayers) {
    let window = layers.read()
    let tops = tops(in: window)
    let grounds = layers.grounds()
    var lefts: [CGFloat: Int] = [:]
    var found: [(size: CGSize, words: String, height: CGFloat, over: CGFloat, left: CGFloat)] = []
    for thing in window.beside.values {
      // A note has a ground as wide as itself, half a gap higher and lower than it is.
      let middle = CGPoint(x: thing.frame.midX, y: thing.frame.midY)
      guard let ground = grounds.first(where: { $0.contains(middle) }) else { continue }
      let top = ground.minY / scale + Measure.noteSpacing / 2
      let height = ground.height / scale - Measure.noteSpacing
      let near = notes.indices.min { abs(tops[$0] - top) < abs(tops[$1] - top) }
      guard let near, abs(tops[near] - top) < 2, abs(notes[near].height - height) < 1 else { continue }
      found.append(
        (
          thing.frame.size, notes[near].title, notes[near].height, thing.frame.minY / scale - top,
          (thing.frame.minX - window.marginLeft).rounded()
        ))
    }
    // The title is the highest thing at the left edge of the words.
    for one in found { lefts[one.left, default: 0] += 1 }
    guard let left = lefts.keys.filter({ lefts[$0, default: 0] > found.count / 5 }).min() else { return }
    self.left = left
    var offsets: [CGFloat: [CGFloat]] = [:]
    // The words at the foot of the margin can lie over a note, and begin higher than it does.
    for (height, ones) in Dictionary(grouping: found.filter { $0.left == left && $0.over >= 0 }, by: \.height) {
      let highest = ones.map(\.over).min() ?? 0
      for one in ones where one.over < highest + 1 {
        offsets[height, default: []].append(one.over)
        if let index = titles.firstIndex(where: { $0.size == one.size }) {
          titles[index].words.insert(one.words)
        } else {
          titles.append(Title(size: one.size, words: [one.words]))
        }
      }
    }
    over = offsets.mapValues { $0.sorted()[$0.count / 2] }
  }

  /// Where each note begins if it stands where it belongs, in points from the top of the window.
  private func tops(in window: SeenWindow) -> [CGFloat] {
    guard let seen = window.sheets.first else { return notes.map { _ in 0 } }
    let known = Dictionary(window.sheets.map { ($0.page, $0.frame) }, uniquingKeysWith: { first, _ in first })
    let base = layout.sheets[seen.page].frame
    let larger = seen.frame.height / base.height
    func frame(_ page: Int) -> (top: CGFloat, height: CGFloat) {
      if let frame = known[page] { return (frame.minY / scale, frame.height / scale) }
      let sheet = layout.sheets[page].frame
      return ((seen.frame.minY + (sheet.minY - base.minY) * larger) / scale, sheet.height * larger / scale)
    }
    let first = frame(0).top
    // Whole numbers of a much smaller measure, so that nothing is rounded that matters.
    let fine: CGFloat = 256
    let items = notes.enumerated().map { number, note in
      let (top, height) = frame(note.page)
      return NoteLayout.Item(
        id: number, anchor: (top + note.place * height - first) * fine, height: note.height * fine,
        start: note.start * fine)
    }
    var tops = [CGFloat](repeating: 0, count: notes.count)
    for place in NoteLayout.places(for: items, active: nil, spacing: Measure.noteSpacing * fine, top: highest * fine) {
      tops[place.id] = place.top / fine + first
    }
    return tops
  }

  func level(_ window: SeenWindow) -> Level? {
    guard !isEmpty, window.marginLeft > 0 else { return nil }
    let tops = tops(in: window)
    // Clear of the head, under which notes fade, and of the foot.
    let top = window.view.minY / scale + layout.paperTop
    let clear = (top + highest + Self.soft)...max(top + highest + Self.soft, window.view.maxY / scale - Self.foot)
    var byWords: [String: [Int]] = [:]
    for (number, note) in notes.enumerated() { byWords[note.title, default: []].append(number) }
    var off: [CGFloat] = []
    var strengths: [CGFloat] = []
    var known: Set<Int> = []
    for thing in window.beside.values where abs(thing.frame.minX - window.marginLeft - left) <= 1.5 {
      guard let title = title(thing.frame.size) else { continue }
      let y = thing.frame.minY / scale
      let ones = title.words.flatMap { byWords[$0] ?? [] }
      func way(_ number: Int) -> CGFloat { y - over[notes[number].height, default: 0] - tops[number] }
      guard let number = ones.min(by: { abs(way($0)) < abs(way($1)) }) else { continue }
      known.insert(number)
      guard clear.contains(y) || clear.contains(tops[number]) else { continue }
      off.append(abs(way(number)))
      if clear.contains(y) { strengths.append(thing.strength) }
    }
    let missing = tops.indices.count { clear.contains(tops[$0]) && !known.contains($0) && isKnown(notes[$0].title) }
    guard !off.isEmpty else { return Level(missing: missing) }
    off.sort()
    strengths.sort()
    return Level(
      worst: off[off.count - 1], middle: off[off.count / 2], palest: strengths.first ?? 1,
      strength: strengths.isEmpty ? 1 : strengths[strengths.count / 2], count: off.count, missing: missing)
  }

  /// A title that doesn't lie on whole pixels has one more of them.
  private func title(_ size: CGSize) -> Title? {
    let near = titles.min { abs($0.size.width - size.width) < abs($1.size.width - size.width) }
    guard let near, abs(near.size.width - size.width) <= 1, abs(near.size.height - size.height) <= 1 else { return nil }
    return near
  }

  private func isKnown(_ words: String) -> Bool { titles.contains { $0.words.contains(words) } }
}

extension MarginNote {
  /// Whether it is about a blank.
  fileprivate var waits: Bool {
    switch kind {
    case .waiting, .suggestion, .stop, .savable, .kept, .today: true
    default: false
    }
  }
}
