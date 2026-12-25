import CoreGraphics

/// Where letters stand on lines that touch each other.
///
/// PDFKit takes two lines for one if they lie a little on each other, as they do in a table with tight rows or where the
/// lines are less than a font size apart. Then the last letter of the first one is followed by the first letter of the next,
/// far to the left of it, and it says of both, and of a few that follow, that they reach over each other: *Mrs* at the
/// beginning of a line can seem to stand under the end of the line above. How high they stand is right, and only that.
///
/// It lets each two letters meet in the middle between them, one pair after another. A letter keeps its other side then, so
/// one whose neighbour lies behind it is turned over, and the next one starts from the wrong side of it:
///
///     meeting = (right side of a letter as it is by now + left side of the next one) / 2
///     the letter grows by (meeting - its right side), and the next one begins at the meeting
///
/// That can be taken back, from the last letter that is right to the first one that is right again, which takes five or six
/// letters. Between two lines it puts a space of its own if the file has none, and that says whether this was understood: it
/// begins where the one line ends, and ends where the other begins. `LineJumpsTests` tries both ways on many lines.
struct LineJumps {
  /// Where the letters stand that PDFKit says wrongly, by their number as it counts them. Null for its own space.
  private(set) var places: [Int: CGRect] = [:]
  /// The first letters of the lines that it added to others.
  private(set) var starts: Set<Int> = []

  private let said: [CGRect]
  /// How high a letter is on this page, and how wide a space.
  private let height: CGFloat
  private let space: CGFloat

  /// - Parameter said: What it says of all letters of a page, as if their lines lay flat. A space is as wide as it is, and
  ///   has no height.
  init(_ said: [CGRect]) {
    self.said = said
    func middle(_ sizes: [CGFloat]) -> CGFloat? { sizes.isEmpty ? nil : sizes.sorted()[sizes.count / 2] }
    let height = middle(said.map(\.height).filter { $0 > 0 }) ?? 0
    self.height = height
    space =
      middle(
        said.indices.dropFirst().dropLast().filter { index in
          said[index].height == 0 && Self.isSame(said[index - 1].maxX, said[index].minX)
            && Self.isSame(said[index].maxX, said[index + 1].minX)
            && abs(said[index + 1].minY - said[index].minY) < height * 0.6
        }.map { said[$0].width }) ?? height * 0.4
    // The letter that is looked at, and after a jump where it begins and where it was left to begin.
    var (letter, line): (Int, Line?) = (0, nil)
    while letter < said.count {
      if let now = line {
        line = follow(letter, now)
      } else if letter + 1 < said.count {
        line = jump(from: letter, meeting: said[letter].minX) ?? jump(from: letter, meeting: said[letter].maxX)
      }
      letter = max(line?.letter ?? 0, letter + 1)
    }
  }

  /// A line that was added to another one, from one of its letters on.
  private struct Line {
    var letter: Int
    /// Where it really begins.
    var left: CGFloat
    /// Where it was left to begin.
    var meeting: CGFloat
  }

  private static func isSame(_ one: CGFloat, _ other: CGFloat) -> Bool { abs(one - other) < 0.02 }

  /// Whether a letter stands on another line than another one: higher or lower by more than a tail hangs down, or the swing of
  /// a letter in handwriting. Of a space it is said exactly where its line is, so there it can be asked more strictly.
  private func isOnOtherLine(_ letter: Int, than other: Int) -> Bool {
    abs(said[letter].minY - said[other].minY) > height * (said[other].height == 0 ? 0.9 : 0.6)
  }

  /// A quotation mark or a dash stands above its line, and says little about where that is.
  private func isMark(_ letter: Int) -> Bool { said[letter].height > 0 && said[letter].height < height * 0.6 }

  /// Puts a letter in its place if another line follows it.
  ///
  /// - Parameters:
  ///   - meeting: Where this letter was left to begin.
  ///   - left: Where it really begins, if that is known.
  /// - Returns: The first letter of the other line, or nil if there is none.
  private mutating func jump(from last: Int, meeting: CGFloat, left known: CGFloat? = nil) -> Line? {
    let (box, next) = (said[last], said[last + 1])
    let isUsual = Self.isSame(box.minX, meeting)
    let turn = isUsual ? box.maxX : box.minX
    // Nearly always the next one begins where this one ends.
    if isUsual, Self.isSame(next.minX, turn), box.height > 0 || !isOnOtherLine(last + 1, than: last) { return nil }
    let line: Line
    let end: CGFloat
    if let between = between(last, meeting: meeting, turn: turn) {
      line = Line(letter: last + 2, left: between.left, meeting: between.meeting)
      // It also puts one between two letters of one line that are set into each other, such as *Yo*.
      let isSetInto = isMark(last) || isMark(last + 2) || !isOnOtherLine(last + 2, than: last)
      guard line.left < known ?? meeting || !isSetInto else { return nil }
      end = between.end
      places[last + 1] = .null
    } else if box.height == 0, isOnOtherLine(last + 1, than: last),
      Self.isSame(next.maxX, turn) || Self.isSame(next.minX, turn)
    {
      // A space of the file itself. How wide it is nobody says any more, but the others are about as wide.
      end = meeting + space
      line = Line(letter: last + 1, left: 2 * turn - end, meeting: turn)
      guard line.left < (isMark(last + 1) ? meeting : end) else { return nil }
    } else {
      return nil
    }
    let left = known ?? meeting
    places[last] = CGRect(x: min(left, end), y: box.minY, width: abs(end - left), height: box.height)
    if isOnOtherLine(line.letter, than: last), !isMark(last) || line.left < meeting - height * 2 {
      starts.insert(line.letter)
    }
    return line
  }

  /// The space that PDFKit puts between two lines: where the first letter of the next line meets it, where that line begins,
  /// and where the last one ended. Nil if there is none, which its own arithmetic says.
  private func between(
    _ last: Int, meeting: CGFloat, turn: CGFloat
  ) -> (meeting: CGFloat, left: CGFloat, end: CGFloat)? {
    guard last + 2 < said.count else { return nil }
    let (space, first) = (said[last + 1], said[last + 2])
    // It is said to be as high as the letter before it, which no space of the file is.
    guard space.height > 0, abs(space.minY - said[last].minY) < 0.01, abs(space.height - said[last].height) < 0.01
    else {
      return nil
    }
    // Its two ends are now and then a hair away from those of the letters beside it.
    let room = height * 0.1
    var best: (far: CGFloat, meeting: CGFloat, left: CGFloat, end: CGFloat)?
    for next in [first.maxX, first.minX] {
      let left = (space.minX + next) / 2
      let isNear = abs((space.maxX * 2 + space.minX - next) / 2 - next)
      // The last letter may have been turned over itself, by another line above.
      for end in [2 * turn - left, turn - (meeting + left) / 2 + meeting] where left < end {
        let middle = (max(end, meeting) + left) / 2
        let isMet = end < meeting + 0.02 ? 0 : abs(middle - turn)
        let far = max(isNear, isMet, abs(end + middle - left - space.maxX) / 2)
        if far < room, far < best?.far ?? room { best = (far, next, left, end) }
      }
    }
    return best.map { ($0.meeting, $0.left, $0.end) }
  }

  /// Puts the next letter of such a line in its place. Nil if the one after it is right again.
  private mutating func follow(_ letter: Int, _ line: Line) -> Line? {
    let (box, left, meeting) = (said[letter], line.left, line.meeting)
    func place(_ right: CGFloat) -> CGRect {
      CGRect(x: min(left, right), y: box.minY, width: abs(right - left), height: box.height)
    }
    let (begins, ends) = (Self.isSame(box.minX, meeting), Self.isSame(box.maxX, meeting))
    guard begins || ends else { return nil }
    // This line ends here as well, and the next one is added to it.
    if letter + 1 < said.count {
      if let next = jump(from: letter, meeting: meeting, left: left) { return next }
      // Of a letter without any width both sides can be the one.
      if box.width < 1,
        let next = jump(from: letter, meeting: box.minX, left: left)
          ?? jump(from: letter, meeting: box.maxX, left: left)
      {
        return next
      }
    }
    if begins {
      places[letter] = place(box.maxX)
      return nil
    }
    // It is turned over. Where it meets the next one is one of the sides of that, and the right one of the two lets them
    // stand beside each other. If neither does, it is the last one of all.
    let sides = letter + 1 < said.count ? [said[letter + 1].maxX, said[letter + 1].minX] : []
    let ways = sides.map { next in (next: next, right: box.minX - next + meeting, left: 2 * next - meeting) }
      .filter { $0.right <= meeting + 0.02 }
      .map { (way: $0, far: abs(box.height == 0 ? $0.right - left - space : $0.left - $0.right)) }
    guard let best = ways.min(by: { $0.far < $1.far }), best.far < max(height, space) * 1.5 else {
      places[letter] = place(box.minX)
      return nil
    }
    places[letter] = place(best.way.right)
    if box.height == 0, best.way.left < left, isOnOtherLine(letter + 1, than: letter) { starts.insert(letter + 1) }
    return Line(letter: letter + 1, left: best.way.left, meeting: best.way.next)
  }
}
