import CoreGraphics
import FormReading
import MarginCore

// Blanks that were known by another name when something was said about them.
//
// The name of a blank is made of its kind and its place. So it has another one as soon as the reader finds its edge a
// little further on or takes it for a line to sign. What was filled in and what isn't needed is still kept by the old
// name, and nobody may be asked for either again.

extension [FormBlank] {
  /// The same blanks, with the names that the answers on a page know them by.
  ///
  /// - Parameter said: What the person said about blanks, which weren't needed and which were missed.
  func named(asOn page: Page, _ said: WorkState.Blanks) -> [FormBlank] {
    var blanks = self
    var names = Set(map(\.id))
    let own = Set((said.added[page.id] ?? []).map(\.id))
    // One that is known by its name can't be meant by another one as well.
    let answers = page.marks.compactMap(\.answer)
    let answered = Set(answers.compactMap(\.blank))
    let old = answers.compactMap { answer in answer.blank.flatMap { names.contains($0) ? nil : (name: $0, answer) } }
    for (name, answer) in old where own.contains(name) {
      // Where nothing was found once, somebody has made a blank and filled it in. That is this one.
      blanks.removeAll { $0.holds(answer) }
    }
    for (name, answer) in old where !own.contains(name) {
      let place = blanks.indices.filter { !answered.contains(blanks[$0].id) && blanks[$0].holds(answer) }
        .max { blanks[$0].area.common(with: answer.area) < blanks[$1].area.common(with: answer.area) }
      guard let place, names.insert(name).inserted else { continue }
      blanks[place].id = name
      // Whoever wrote on a line that wasn't known as one to sign has written there, and it isn't empty.
      if blanks[place].kind == .signature { blanks[place].kind = .line }
    }
    for name in said.ignored[page.id] ?? [] where !names.contains(name) {
      guard let spot = FormBlank.spot(of: name, on: page) else { continue }
      let place = blanks.firstIndex { blank in
        (blank.kind == .tick) == spot.isTick && !answered.contains(blank.id)
          && blank.area.insetBy(dx: -1, dy: -1).contains(spot.middle)
      }
      guard let place, names.insert(name).inserted else { continue }
      blanks[place].id = name
    }
    return blanks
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

  /// Where a blank was, from its name: *line 317 643*. The reader measures like the file, and `LabelledRoom` like the
  /// page as it is seen.
  fileprivate static func spot(of name: String, on page: Page) -> (middle: CGPoint, isTick: Bool)? {
    let parts = name.split(separator: " ")
    guard parts.count == 3, let x = Double(parts[1]), let y = Double(parts[2]) else { return nil }
    let middle = CGPoint(x: x, y: y)
    if parts[0] == "room" { return (middle, false) }
    guard let kind = Kind(rawValue: String(parts[0])) else { return nil }
    return (middle.applying(page.fromFile), kind == .tick)
  }
}

extension CGRect {
  /// How large a part of the paper two places have in common.
  fileprivate func common(with other: CGRect) -> CGFloat {
    let part = intersection(other)
    return part.isNull ? 0 : part.width * part.height
  }
}
