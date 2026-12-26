import CoreGraphics
import FormReading
import MarginCore

// Blanks that were known by another name when something was said about them.
//
// The name of a blank is made of its kind and its place. So it has another one as soon as the reader finds its edge a
// little further on, takes it for a line to sign, or reads the page again after it was laid straight. What was filled in
// and what isn't needed is still kept by the old name, and nobody may be asked for either again.
//
// One thing comes before that: a line to sign never goes, and never counts as done, because of something that was typed,
// said or kept about another blank. In doubt somebody is asked once more. Otherwise a form that nobody has signed would
// be ready to send.

extension [FormBlank] {
  /// The same blanks, with the names that the answers on a page know them by.
  ///
  /// - Parameter said: What the person said about blanks, which weren't needed and which were missed.
  func named(asOn page: Page, _ said: WorkState.Blanks) -> [FormBlank] {
    let answers = page.marks.compactMap(\.answer)
    let ignored = said.ignored[page.id] ?? []
    guard !isEmpty, !answers.isEmpty || !ignored.isEmpty else { return self }
    let own = Set((said.added[page.id] ?? []).map(\.id))
    var names = NamesOfBlanks(self)
    // A name alone says nothing: another blank can lie now where this one was, and have its name.
    var old: [(name: String, answer: Answer)] = []
    for answer in answers {
      guard let name = answer.blank, !own.contains(name) else { continue }
      if !names.keep(name, for: answer) { old.append((name, answer)) }
    }
    for (name, answer) in old { names.find(name, for: answer, on: page) }
    for answer in answers where answer.blank.map(own.contains) == true { names.leaveOut(wroteOverBy: answer) }
    for name in ignored.sorted() { names.find(ignored: name, on: page) }
    return names.blanks(besides: Set(old.map(\.name)))
  }
}

/// Which name each blank of a page gets. No name is given twice.
private struct NamesOfBlanks {
  private var blanks: [FormBlank]
  /// Where each name that the reader gave them stands in the list.
  private let places: [String: Int]
  private var given: [Int: String] = [:]
  private var names: Set<String> = []
  private var gone: Set<Int> = []
  /// The blanks by height, because a page can have hundreds of them, and hundreds of answers as well.
  private lazy var rows: [Int: [Int]] = {
    var rows: [Int: [Int]] = [:]
    for index in blanks.indices {
      for row in Self.rows(of: blanks[index].area) { rows[row, default: []].append(index) }
    }
    return rows
  }()
  private static let step: CGFloat = 24

  init(_ blanks: [FormBlank]) {
    self.blanks = blanks
    places = Dictionary(blanks.indices.map { (blanks[$0].id, $0) }, uniquingKeysWith: { first, _ in first })
  }

  private static func rows(of area: CGRect) -> ClosedRange<Int> {
    func row(_ height: CGFloat) -> Int { Int((min(max(height, -20_000), 20_000) / step).rounded(.down)) }
    return row(area.minY)...row(area.maxY)
  }

  /// Those that may lie at a place, some of them more than once, without those that have their name already.
  private mutating func free(near area: CGRect) -> [Int] {
    let (rows, given) = (rows, given)
    return Self.rows(of: area).flatMap { rows[$0] ?? [] }.filter { given[$0] == nil }
  }

  private mutating func give(_ name: String, to place: Int) {
    given[place] = name
    names.insert(name)
  }

  /// Returns false if the blank with this name isn't the one in which the answer was written.
  mutating func keep(_ name: String, for answer: Answer) -> Bool {
    guard let place = places[name], given[place] == nil, blanks[place].holds(answer) else { return false }
    give(name, to: place)
    return true
  }

  /// Gives the blank in which an answer was written the name that the answer knows.
  mutating func find(_ name: String, for answer: Answer, on page: Page) {
    guard !names.contains(name) else { return }
    let before = BlankName(name)
    let place = free(near: answer.area).filter { index in
      let blank = blanks[index]
      guard blank.holds(answer) else { return false }
      // Only the very same place, which wasn't known as one to sign when somebody wrote there.
      guard blank.kind == .signature else { return true }
      return before?.kind.isWritten == true && before?.lies(in: blank.area, on: page) == true
        && blank.isWrittenIn(by: answer)
    }.max { blanks[$0].area.common(with: answer.area) < blanks[$1].area.common(with: answer.area) }
    guard let place else { return }
    give(name, to: place)
    // Whoever wrote on it has done what there was to do, and isn't asked again.
    if blanks[place].kind == .signature { blanks[place].kind = .line }
  }

  /// Where nothing was found once, somebody has made a blank and filled it in. The one that is found there now is the same,
  /// and nobody is asked for it. That is the one on which the letters stand, and not one that they only reach into: whoever
  /// clicks a little under a line has made a blank beside it.
  mutating func leaveOut(wroteOverBy answer: Answer) {
    guard let foot = answer.foot else { return }
    let place = free(near: CGRect(origin: foot, size: .zero).insetBy(dx: -4, dy: -4)).filter {
      blanks[$0].kind != .signature && blanks[$0].isWrittenIn(by: answer)
    }.min { blanks[$0].area.distance(to: foot) < blanks[$1].area.distance(to: foot) }
    if let place { gone.insert(place) }
  }

  /// Finds a blank that isn't needed by the place in its name.
  mutating func find(ignored name: String, on page: Page) {
    guard places[name] == nil, !names.contains(name), let before = BlankName(name), let middle = before.middle(on: page)
    else { return }
    let place = free(near: CGRect(origin: middle, size: .zero).insetBy(dx: -1, dy: -1)).filter {
      before.kind.isLike(blanks[$0].kind) && before.lies(in: blanks[$0].area, on: page)
    }.min { blanks[$0].area.middle.distance(to: middle) < blanks[$1].area.middle.distance(to: middle) }
    if let place { give(name, to: place) }
  }

  /// - Parameter others: Names that belong to something else, so that none of the rest may have them.
  func blanks(besides others: Set<String>) -> [FormBlank] {
    var taken = names
    return blanks.indices.filter { !gone.contains($0) }.map { place in
      var blank = blanks[place]
      if let name = given[place] {
        blank.id = name
      } else if others.contains(blank.id) || !taken.insert(blank.id).inserted {
        // It is found again by its place, whatever number stands behind that.
        let name = blank.id
        var number = 2
        while others.contains("\(name) \(number)") || !taken.insert("\(name) \(number)").inserted { number += 1 }
        blank.id = "\(name) \(number)"
      }
      return blank
    }
  }
}

/// What a blank is called: *line 317 643*. The place is the middle of it, measured like the file, so that it is the same
/// however the page was turned or cropped. A page that was laid straight is another picture, and *straight line 301 411*
/// is a place on that.
struct BlankName {
  enum Kind: String {
    case line, block, comb, tick, signature
    /// Empty paper beside a label, see `LabelledRoom`.
    case paper
    /// The same as versions up to 0.9.4 called it. They measured it on the page as it was seen.
    case room

    var isWritten: Bool { self != .tick && self != .signature }

    fileprivate func isLike(_ kind: FormBlank.Kind) -> Bool {
      switch kind {
      case .tick: self == .tick
      case .signature: self == .signature
      case .line, .block, .comb: isWritten
      }
    }
  }

  let kind: Kind
  fileprivate let middle: CGPoint
  /// Whether it is about a page that was laid straight.
  let isStraight: Bool
  private static let straight = "straight"

  /// - Parameter middle: Measured like the file.
  init(_ kind: Kind, at middle: CGPoint, isStraight: Bool) {
    (self.kind, self.middle, self.isStraight) = (kind, middle, isStraight)
  }

  /// Nil if it isn't the name of a place on any page, whoever wrote it. A number behind it only tells it from another one.
  init?(_ name: String) {
    var parts = name.split(separator: " ")
    isStraight = parts.first.map(String.init) == Self.straight
    if isStraight { parts.removeFirst() }
    guard (3...4).contains(parts.count), let kind = Kind(rawValue: String(parts[0])), let x = Double(parts[1]),
      let y = Double(parts[2]), abs(x) <= Limits.pageOffset, abs(y) <= Limits.pageOffset
    else { return nil }
    (self.kind, middle) = (kind, CGPoint(x: x, y: y))
  }

  var text: String {
    "\(isStraight ? Self.straight + " " : "")\(kind.rawValue) \(Int(middle.x.rounded())) \(Int(middle.y.rounded()))"
  }

  /// Where it is on a page as it is seen. Nil if that can't be said, such as for a place on the page as it was before it
  /// was laid straight, or only after that.
  func middle(on page: Page) -> CGPoint? {
    guard isStraight == page.hasOriginal else { return nil }
    guard kind == .room else { return middle.applying(page.fromFile) }
    // Nobody knows whether that was before or after the page was turned or cropped.
    return page.turn == .none && !page.isTrimmed ? middle : nil
  }

  fileprivate func lies(in area: CGRect, on page: Page) -> Bool {
    middle(on: page).map(area.insetBy(dx: -1, dy: -1).contains) == true
  }
}

extension FormBlank {
  /// Whether an answer was written in this place, by whatever name it was known.
  fileprivate func holds(_ answer: Answer) -> Bool {
    let isTick = if case .tick = answer.place { true } else { false }
    guard isTick == (kind == .tick) else { return false }
    let least = min(area.width * area.height, answer.area.width * answer.area.height)
    return area.common(with: answer.area) > least * 0.5
  }

  /// Whether the letters of an answer stand in it. A click up to three points under a line still means that line.
  fileprivate func isWrittenIn(by answer: Answer) -> Bool {
    guard kind != .tick, let foot = answer.foot else { return false }
    let way = answer.way
    return area.contains(foot) || area.contains(CGPoint(x: foot.x - way.dy * 3, y: foot.y + way.dx * 3))
  }
}

extension FormBlank {
  /// Whether something that an earlier version has put on the page stands on a line that it didn't know as one to sign.
  ///
  /// - Parameter all: The blanks of the page. What was drawn in another one says nothing about this.
  func wasDone(by earlier: Set<Mark.ID>, on page: Page, among all: [FormBlank]) -> Bool {
    guard isNewToSign == true, !earlier.isEmpty else { return false }
    return page.marks.contains { mark in
      guard earlier.contains(mark.id) else { return false }
      switch mark.kind {
      case .text(let note): return note.stands(in: area)
      case .answer(let answer): return isWrittenIn(by: answer)
      case .pen:
        // A name that is written by hand rises over its line, and goes under it here and there.
        let middle = mark.frame.middle
        return area.insetBy(dx: -4, dy: -12).contains(middle)
          && !all.contains { $0.id != id && $0.area.contains(middle) }
      default: return false
      }
    }
  }
}

extension WorkState {
  /// What stands on the pages of kept work and can be on a line to sign that the version before this one didn't know.
  func earlierMarks(on packet: Packet) -> Set<Mark.ID> {
    if let earlierMarks { return Set(earlierMarks) }
    let own = Set(blanks.added.values.joined().map(\.id))
    let all = (packet.pages + packet.heldPages).flatMap { $0.marks + $0.cutOff }
    return Set(
      all.filter { mark in
        switch mark.kind {
        case .pen, .text: true
        case .answer(let answer): answer.blank.map(own.contains) == true
        default: false
        }
      }.map(\.id))
  }
}

extension Answer {
  /// Which way its letters run.
  fileprivate var way: CGVector {
    guard case .letters(_, _, let angle) = place else { return CGVector(dx: 1, dy: 0) }
    let whole = angle - CGFloat(turn.count) * .pi / 2
    return CGVector(dx: cos(whole), dy: sin(whole))
  }

  /// Halfway along the line on which its first letters stand. Nil for a tick.
  fileprivate var foot: CGPoint? {
    guard case .letters(let runs, _, _) = place, let start = runs.first?.origin else { return nil }
    let along = (area.midX - start.x) * way.dx + (area.midY - start.y) * way.dy
    return CGPoint(x: start.x + along * way.dx, y: start.y + along * way.dy)
  }
}

extension WorkState.Blanks {
  /// Remembers where the blanks that aren't needed lie on a page that was laid straight, beside where they were: Undo can
  /// bring the page back as it was.
  ///
  /// - Parameters:
  ///   - page: As it was before.
  ///   - move: Where each point of it went.
  mutating func follow(_ page: Page, _ move: (CGPoint) -> CGPoint) {
    guard let names = ignored[page.id] else { return }
    let straight = names.compactMap(BlankName.init).compactMap { name in
      // The straight page is measured as it is seen until somebody turns it.
      name.middle(on: page).map { middle in
        BlankName(name.kind == .room ? .paper : name.kind, at: move(middle), isStraight: true).text
      }
    }
    let all = names.filter { BlankName($0)?.isStraight != true }.union(straight)
    ignored[page.id] = all.isEmpty ? nil : all
  }

  /// The same the other way round, once the sheet is shown again as it was before. What was said last was said of the
  /// straight page, so nothing else counts any more.
  ///
  /// - Parameters:
  ///   - sheet: See `Page.beforeStraightening`.
  ///   - moveBack: Where each point of the straight page was. Nil if nobody can say, and then all are asked for again.
  mutating func goBack(to sheet: Page, _ moveBack: ((CGPoint) -> CGPoint)?) {
    guard let names = ignored[sheet.id] else { return }
    let toFile = sheet.fromFile.inverted()
    let straight = names.filter { BlankName($0)?.isStraight == true }
    let before = straight.compactMap(BlankName.init).compactMap { name in
      moveBack.map { BlankName(name.kind, at: $0(name.middle).applying(toFile), isStraight: false).text }
    }
    let all = straight.union(before)
    ignored[sheet.id] = all.isEmpty ? nil : all
  }
}

extension CGRect {
  fileprivate var middle: CGPoint { CGPoint(x: midX, y: midY) }

  /// How large a part of the paper two places have in common.
  fileprivate func common(with other: CGRect) -> CGFloat {
    let part = intersection(other)
    return part.isNull ? 0 : part.width * part.height
  }
}

extension CGPoint {
  fileprivate func distance(to other: CGPoint) -> CGFloat { hypot(x - other.x, y - other.y) }
}
