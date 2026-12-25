import CoreGraphics

/// Where the lines of the list are. All are as high as each other, so nothing has to be counted, however many there are.
struct PrivateLinesLayout {
  /// A line that the keys can be at.
  enum Line: Hashable {
    case kind(PrivateKind)
    case detail(Int)
  }

  /// Of a line, before it grows with the text.
  static let height: CGFloat = 28
  /// Over a kind, and over the first one that begins off.
  private static let overKind: CGFloat = 7
  private static let overOthers: CGFloat = 12

  struct Section {
    let kind: PrivateList.Kind
    /// Where its line begins, and its first detail.
    let top: CGFloat
    let detailsTop: CGFloat
    let foot: CGFloat
  }

  let line: CGFloat
  let sections: [Section]
  let foot: CGFloat

  init(_ kinds: [PrivateList.Kind], _ theme: Theme) {
    line = theme.line(Self.height)
    var (sections, y): ([Section], CGFloat) = ([], 0)
    for kind in kinds {
      let isAfterDetails = sections.last.map { $0.foot > $0.detailsTop } ?? false
      let over =
        kind.canClose && !sections.isEmpty ? isAfterDetails ? Self.overOthers : 0 : Self.overKind
      let top = y + theme.line(over)
      let foot = top + line * CGFloat(1 + (kind.isOpen ? kind.details.count : 0))
      sections.append(Section(kind: kind, top: top, detailsTop: top + line, foot: foot))
      y = foot
    }
    (self.sections, foot) = (sections, y)
  }

  /// How many lines there are.
  var count: Int { sections.reduce(0) { $0 + 1 + ($1.kind.isOpen ? $1.kind.details.count : 0) } }

  func line(at y: CGFloat) -> Line? {
    guard let section = sections.first(where: { y >= $0.top && y < $0.foot }) else { return nil }
    if y < section.detailsTop { return .kind(section.kind.kind) }
    let index = Int((y - section.detailsTop) / line)
    return .detail(min(section.kind.details.lowerBound + index, section.kind.details.upperBound - 1))
  }

  /// Where a line is, from the top. Nil if it can't be seen because its kind is closed.
  func top(of line: Line) -> CGFloat? {
    switch line {
    case .kind(let kind): return sections.first { $0.kind.kind == kind }?.top
    case .detail(let id):
      guard let section = section(of: id), section.kind.isOpen else { return nil }
      return section.detailsTop + CGFloat(id - section.kind.details.lowerBound) * self.line
    }
  }

  func section(of detail: Int) -> Section? { sections.first { $0.kind.details.contains(detail) } }

  /// Those of which a part lies between two heights.
  func lines(from top: CGFloat, to foot: CGFloat) -> [Line] {
    sections.filter { $0.top < foot && $0.foot > top }.flatMap { section -> [Line] in
      let kind: [Line] = section.detailsTop > top ? [.kind(section.kind.kind)] : []
      guard section.kind.isOpen, !section.kind.details.isEmpty, foot > section.detailsTop else { return kind }
      let count = section.kind.details.count
      let first = min(max(Int((top - section.detailsTop) / line), 0), count - 1)
      let last = min(max(Int(((foot - section.detailsTop) / line).rounded(.up)) - 1, first), count - 1)
      let start = section.kind.details.lowerBound
      return kind + (start + first...start + last).map(Line.detail)
    }
  }

  /// The one so many lines further, or the last there is.
  func line(_ steps: Int, from line: Line) -> Line? {
    guard let here = number(of: line) else { return nil }
    return self.line(number: min(max(here + steps, 0), count - 1))
  }

  func number(of line: Line) -> Int? {
    var before = 0
    for section in sections {
      let details = section.kind.details
      if line == .kind(section.kind.kind) { return before }
      if case .detail(let id) = line, section.kind.isOpen, details.contains(id) {
        return before + 1 + id - details.lowerBound
      }
      before += 1 + (section.kind.isOpen ? details.count : 0)
    }
    return nil
  }

  func line(number: Int) -> Line? {
    var rest = number
    for section in sections where rest >= 0 {
      if rest == 0 { return .kind(section.kind.kind) }
      let count = section.kind.isOpen ? section.kind.details.count : 0
      if rest <= count { return .detail(section.kind.details.lowerBound + rest - 1) }
      rest -= 1 + count
    }
    return nil
  }
}
