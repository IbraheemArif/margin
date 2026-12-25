import CoreGraphics
import PDFKit

/// A fillable field built into the PDF, in upright page space.
struct PageField {
  var rect: CGRect
  var field: Blank.Field
  var isFilled: Bool
  var isMultiline: Bool
  /// How many squares a comb field has.
  var cells: Int?
  /// Worked out by the form itself, or locked.
  var isReadOnly = false
  /// What a box to tick is called in the file while it is ticked.
  private var state: String?

  /// The fields on a page, and the places where something was added on top of the print.
  static func read(_ page: PDFPage, in space: PageSpace) -> (fields: [PageField], covered: [CGRect]) {
    var fields: [PageField] = []
    var covered: [CGRect] = []
    for annotation in page.annotations.prefix(Limits.fields) {
      let whole = annotation.bounds.standardized.applying(space.fromPage)
      guard [whole.minX, whole.minY, whole.maxX, whole.maxY].allSatisfy(\.isFinite), annotation.shouldDisplay else {
        continue
      }
      guard !isHidden(annotation) else { continue }
      let rect = whole.intersection(space.bounds)
      guard !rect.isNull, rect.area < space.bounds.area * 0.6 else { continue }
      let type = (annotation.type ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
      if type == "Widget" {
        if let field = PageField(annotation, rect: rect) { fields.append(field) }
      } else if type == "Ink" {
        covered += strokes(of: annotation, from: whole, in: space)
      } else if ["Square", "Circle"].contains(type) {
        // A frame around a place points at it. Only a filled one hides it.
        if annotation.interiorColor.map({ $0.alphaComponent > 0.1 }) == true { covered.append(rect) }
      } else if ["FreeText", "Stamp"].contains(type) {
        covered.append(rect)
      }
    }
    return (withQuestions(fields), covered)
  }

  /// Many offices make the boxes of one question as `c1_1[0]`, `c1_1[1]` and so on, and each stands for another answer.
  /// Boxes that may all be ticked have names of their own there, or all stand for the same `Yes`.
  private static func withQuestions(_ fields: [PageField]) -> [PageField] {
    var fields = fields
    func base(_ field: PageField) -> String? {
      guard field.field.kind == .tick, !field.field.isOneOfSeveral, let name = field.field.name,
        let count = name.firstMatch(of: /\[[0-9]+\]$/)
      else { return nil }
      return String(name[..<count.range.lowerBound])
    }
    for (name, boxes) in Dictionary(grouping: fields.indices, by: { base(fields[$0]) }) where boxes.count > 1 {
      guard let name, Set(boxes.compactMap { fields[$0].state }).count == boxes.count else { continue }
      for index in boxes {
        fields[index].field.name = name
        fields[index].field.isOneOfSeveral = true
      }
    }
    return fields
  }

  /// Hidden fields, and fields that only show on the screen as a button does, can't be answered.
  private static func isHidden(_ annotation: PDFAnnotation) -> Bool {
    let flags = (annotation.value(forAnnotationKey: .flags) as? NSNumber)?.intValue ?? 0
    // Invisible, hidden and not for viewing.
    return flags & (1 | 2 | 32) != 0
  }

  /// The places ink really runs through. A signature covers a line, a ring around it doesn't.
  private static func strokes(of annotation: PDFAnnotation, from whole: CGRect, in space: PageSpace) -> [CGRect] {
    let corner = annotation.bounds.origin
    var found: [CGRect] = []
    for path in annotation.paths ?? [] {
      var piece = CGRect.null
      var count = 0
      for index in 0..<min(path.elementCount, 4_000) {
        var points = [NSPoint](repeating: .zero, count: 3)
        let last =
          switch path.element(at: index, associatedPoints: &points) {
          case .cubicCurveTo: points[2]
          case .quadraticCurveTo: points[1]
          default: points[0]
          }
        let place = CGPoint(x: last.x + corner.x, y: last.y + corner.y).applying(space.fromPage)
        guard place.x.isFinite, place.y.isFinite else { continue }
        piece = piece.union(CGRect(origin: place, size: .zero).insetBy(dx: -1, dy: -1))
        count += 1
        if count == 4 || max(piece.width, piece.height) > 12 {
          found.append(piece)
          piece = CGRect(origin: place, size: .zero).insetBy(dx: -1, dy: -1)
          count = 1
        }
      }
      if !piece.isNull { found.append(piece) }
      if found.count > Limits.fields { break }
    }
    return found.filter { $0.intersects(space.bounds) }
  }

  private init?(_ annotation: PDFAnnotation, rect: CGRect) {
    let kind: Blank.Field.Kind
    var isFilled = false
    switch annotation.widgetFieldType {
    case .text:
      kind = .text
      isFilled = annotation.widgetStringValue?.contains { !$0.isWhitespace } == true
    case .button:
      guard annotation.widgetControlType != .pushButtonControl else { return nil }
      kind = .tick
      isFilled = annotation.buttonWidgetState == .onState
    case .choice:
      kind = .choice
      isFilled = annotation.widgetStringValue?.contains { !$0.isWhitespace } == true
    case .signature: kind = .signature
    default: return nil
    }
    guard rect.width >= 4, rect.height >= 4 else { return nil }
    self.rect = rect
    field = Blank.Field(
      name: annotation.fieldName.map { String($0.prefix(Limits.labelLength)) }, kind: kind,
      isOneOfSeveral: kind == .tick && annotation.widgetControlType == .radioButtonControl)
    self.isFilled = isFilled
    state = kind == .tick ? annotation.buttonWidgetStateString : nil
    isReadOnly = annotation.isReadOnly
    isMultiline = kind == .text && annotation.isMultiline
    let length = annotation.maximumLength
    cells = kind == .text && annotation.hasComb && (2...100).contains(length) ? length : nil
  }
}

extension BlankFinder {
  /// Pairs each form field with the printed blank it belongs to. The print says where, the field only
  /// says what.
  mutating func match(_ fields: [PageField]) {
    var pairs: [(score: CGFloat, field: Int, blank: Int)] = []
    let bands = Bands(Array(candidates.indices)) { candidates[$0].rect }
    for (index, field) in fields.enumerated() {
      for blank in bands.touching(field.rect.insetBy(dx: -14, dy: -14)) {
        if let score = agreement(field, candidates[blank]) { pairs.append((score, index, blank)) }
      }
    }
    var fieldOf: [Int: Int] = [:]
    var matched = Set<Int>()
    for pair in pairs.sorted(by: { $0.score > $1.score }) {
      guard fieldOf[pair.blank] == nil, !matched.contains(pair.field) else { continue }
      fieldOf[pair.blank] = pair.field
      matched.insert(pair.field)
    }

    var kept: [Candidate] = []
    for (index, candidate) in candidates.enumerated() {
      var candidate = candidate
      if let field = fieldOf[index].map({ fields[$0] }) {
        // Someone has already answered here, or nobody can.
        if field.isFilled || field.isReadOnly { continue }
        candidate.field = field.field
        candidate.evidence = .printedAndField
        if field.field.kind == .signature, candidate.kind != .comb { candidate.purpose = .signature }
      }
      kept.append(candidate)
    }
    for (index, field) in fields.enumerated() where !matched.contains(index) && !field.isFilled && !field.isReadOnly {
      // One field for each square of a comb, or two fields for the same line.
      let isRepeat = kept.contains {
        $0.evidence != .fieldOnly && $0.rect.insetBy(dx: -2, dy: -2).contains(field.rect.middle)
      }
      if !isRepeat { kept.append(candidate(for: field)) }
    }
    candidates = kept
  }

  private func agreement(_ field: PageField, _ blank: Candidate) -> CGFloat? {
    let a = field.rect
    let b = blank.rect
    if field.field.kind == .tick || blank.kind == .tick {
      guard field.field.kind == .tick, blank.kind == .tick else { return nil }
      let distance = hypot(a.midX - b.midX, a.midY - b.midY)
      return distance < 15 ? 2 - distance / 15 : nil
    }
    let across = overlap(a.minX...a.maxX, b.minX...b.maxX)
    let apart = max(0, max(a.minY, b.minY) - min(a.maxY, b.maxY))
    guard across > 0.5 * min(a.width, b.width), across > 0.3 * max(a.width, b.width), apart <= 8 else { return nil }
    let shared = overlap(a.minY...a.maxY, b.minY...b.maxY) / max(1, min(a.height, b.height))
    return across / max(a.width, b.width) + shared - apart / 8
  }

  private func candidate(for field: PageField) -> Candidate {
    let rect = field.rect
    let sureness = Sureness("a form field, and nothing printed", 0.3)
    var found: Candidate
    if field.field.kind == .tick {
      let size = min(rect.width, rect.height) * 1.05
      found = Candidate(
        kind: .tick, rect: rect, lines: [.init(lo: rect.minX, hi: rect.maxX, y: rect.midY - size * 0.36)], size: size,
        origin: .field, sureness: sureness)
    } else if let count = field.cells {
      let width = rect.width / CGFloat(count)
      let cells = (0..<count).map {
        CGRect(x: rect.minX + CGFloat($0) * width, y: rect.minY, width: width, height: rect.height)
      }
      found = comb([cells], sureness)
      found.origin = .field
    } else if rect.height >= 41, !field.isMultiline {
      let size = min(12, rect.height * 0.62)
      found = Candidate(
        kind: .line, rect: rect, lines: [.init(lo: rect.minX + 2, hi: rect.maxX - 2, y: rect.midY - size * 0.36)],
        size: size, origin: .field, sureness: sureness)
    } else {
      let writing = writing(in: rect)
      found = Candidate(
        kind: writing.kind, rect: rect, lines: writing.lines, size: writing.size, origin: .field, sureness: sureness)
    }
    found.evidence = .fieldOnly
    found.field = field.field
    if field.field.kind == .signature { found.purpose = .signature }
    return found
  }
}
