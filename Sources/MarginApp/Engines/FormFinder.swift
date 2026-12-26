import CoreGraphics
import FormReading
import Foundation
import MarginCore
import MarginUI
import os

/// Finds the blanks of any document from what is printed on it.
struct FormFinder: FormReading {
  /// Pages that were read already, so that nobody waits for one twice.
  private let pages = OSAllocatedUnfairLock(initialState: Pages())
  /// How many pages were really read, for the tests.
  var timesRead: Int { pages.withLock { $0.count } }

  private struct Pages: Sendable {
    /// The one that was read last comes first.
    private(set) var known: [Known] = []
    private(set) var count = 0

    /// How many are remembered. A drawn one is read in no time, and a scan takes about a second.
    private static let most = (drawn: 8, scans: 300)

    mutating func add(_ page: Known) {
      let all = [page] + known
      let (scans, drawn) = (all.filter(\.reading.isScan), all.filter { !$0.reading.isScan })
      known = Array(drawn.prefix(Self.most.drawn)) + scans.prefix(Self.most.scans)
      count += 1
    }
  }

  private struct Known: Sendable {
    /// What the page looked like, however it was turned since.
    let content: Page.Look
    /// Another file could get the place in memory that this one had, and with it the same look. Nil for a picture.
    weak var file: SourceFile?
    let isPicture: Bool
    let reading: FormReader.Reading
    /// What is printed at the blanks that ask for a date, by their place in the order.
    let atDates: [Int: String]

    func isOf(_ page: Page) -> Bool {
      guard content == page.content else { return false }
      return page.source.map { $0.file === file } ?? isPicture
    }
  }

  /// From here on it is shown to someone who wants to fill something in.
  private static let shown = 0.5
  /// From here on it also counts as something that is left to do.
  private static let counted = 0.8

  func read(_ page: Page, isAsked: Bool) async throws -> FormPage {
    do {
      guard let known = try await known(page, withScans: isAsked) else { return FormPage([]) }
      let found = known.reading.blanks.filter {
        $0.confidence >= Self.shown && page.shows($0.rect.applying(page.fromFile))
      }
      var blanks = found.map { blank(from: $0, on: page, atDates: known.atDates) }
      let words = found.isEmpty ? [] : (try? await PDFKitReader().words(on: page)) ?? []
      if found.count >= 3, !words.isEmpty, let room = LabelledRoom(page) {
        let more = room.blanks(among: words, besides: blanks.map(\.area))
        // The reader knows columns and crooked scans. Only what it didn't see has to find a place among the rest.
        if !more.isEmpty {
          let lean = found.map(\.angle).sorted()[found.count / 2]
          blanks = blanks.joined(by: more, leaning: lean)
        }
      }
      let groups = zip(found, found.map { Self.id(of: $0, on: page) }).compactMap { blank, id in
        blank.field.flatMap { field in field.isOneOfSeveral ? field.name.map { (id, $0) } : nil }
      }
      blanks = blanks.withQuestions(Dictionary(groups, uniquingKeysWith: { first, _ in first }), among: words)
      let sure = Set(found.filter { $0.confidence >= Self.counted }.map { Self.id(of: $0, on: page) })
      // Nobody has to tick every box, but a question that wants one of several ticked waits for it.
      for index in blanks.indices where blanks[index].choice != nil && sure.contains(blanks[index].id) {
        blanks[index].isOptional = false
      }
      blanks = blanks.withOwnDetails(among: words, usual: words.usualStyle)
      let style = words.style(labelling: blanks.filter { $0.kind != .tick }.map(\.area))
      let language = blanks.contains { $0.date != nil } ? PaperLanguage.of(words, on: page) : nil
      for index in blanks.indices {
        blanks[index].take(style)
        blanks[index].date?.language = language
      }
      return FormPage(blanks, isClearlyForm: known.reading.canBeFilledIn)
    } catch FormReadingError.isScan {
      return FormPage([], isLeftOut: true)
    } catch is FormReadingError {
      // Nothing can be said about it, and trying again wouldn't change that.
      return FormPage([])
    }
  }

  func blank(at point: CGPoint, on page: Page) async throws -> FormBlank? {
    // Whoever clicks on a place knows better than any rule that it is one.
    let known = try? await known(page, withScans: true)
    let all = known?.reading.blanks.filter { $0.kind != .signature && $0.kind != .tick } ?? []
    let likely = all.filter { $0.confidence >= Self.shown }
    /// The smallest one at that point.
    func nearest(among found: [Blank]) -> FormBlank? {
      found.map { blank(from: $0, on: page, atDates: known?.atDates ?? [:]) }
        .filter { $0.area.insetBy(dx: -2, dy: -3).contains(point) }
        .min { $0.area.width * $0.area.height < $1.area.width * $1.area.height }
    }
    // What is likely a blank comes before a smaller piece of it that was only considered.
    let found = nearest(among: likely) ?? nearest(among: all)
    let own = found == nil ? try await OwnBlank.at(point, on: page) : nil
    guard var near = found ?? own else { return nil }
    // It looks like all the others on the page, and like the words beside it where there are none. Most of the words of a
    // form can be its small print.
    let words = (try? await PDFKitReader().words(on: page)) ?? []
    let places = likely.map { $0.rect.applying(page.fromFile) }
    near.take(words.style(labelling: places.isEmpty ? [near.area] : places))
    if near.date != nil { near.date?.language = PaperLanguage.of(words, on: page) }
    if own != nil { return near }
    near.id = "added " + near.id
    near.isOptional = true
    return near
  }

  /// Everything that was considered on a page. A page that was laid straight and a photo are pictures, and are read like
  /// any other scan.
  private func known(_ page: Page, withScans: Bool) async throws -> Known? {
    if let known = pages.withLock({ $0.known.first { $0.isOf(page) } }) { return known }
    // Nobody has to look at a picture to know that it is one.
    if page.picture != nil, !withScans { throw FormReadingError.isScan }
    let options = FormReader.Options(minimumConfidence: 0, readsScans: withScans)
    let known = try await ReadingQueue.run { isCancelled in
      try page.withContent { content in
        let reading = try FormReader.readHere(content, options: options, isCancelled: isCancelled)
        // How a date is meant, such as `MM/DD/YYYY`, is often printed under its squares.
        let dates = reading.blanks.filter { $0.purpose == .date }.prefix(100).map { blank in
          (blank.order, content.selection(for: blank.rect.insetBy(dx: -8, dy: -16))?.string ?? "")
        }
        return Known(
          content: page.content, file: page.source?.file, isPicture: page.picture != nil, reading: reading,
          atDates: Dictionary(dates, uniquingKeysWith: { first, _ in first }))
      }
    }
    guard let known else { return nil }
    pages.withLock { $0.add(known) }
    return known
  }

  private func blank(from found: Blank, on page: Page, atDates: [Int: String]) -> FormBlank {
    let rect = found.rect
    let name = found.label ?? Self.name(of: found)
    let isToSign = found.kind == .signature || Self.saysToSign(name) && (found.kind == .line || found.kind == .block)
    var blank = FormBlank(
      id: Self.id(of: found, on: page),
      kind: isToSign ? .signature : FormBlank.Kind(rawValue: found.kind.rawValue) ?? .line,
      area: rect.applying(page.fromFile),
      cells: found.cells.map { $0.applying(page.fromFile) }, name: name,
      detail: Self.asksForCityAndPostcode(name) ? .cityAndPostcode : Self.detail(for: found.purpose, label: name))
    // Nobody has to tick every box, so boxes don't count.
    blank.isOptional = found.kind == .tick || found.confidence < Self.counted
    if found.purpose == .date { blank.date = DateAsked(label: found.label ?? "", printed: atDates[found.order] ?? "") }
    if isToSign { (blank.signer, blank.isNewToSign) = (found.signer, found.isNewToSign ? true : nil) }
    if isToSign, !found.isRuled {
      // In a box there is room on all sides, and no line to stand on.
      blank.writing = FormBlank.Writing(size: 13, foot: blank.area.height * 0.14)
    } else if found.kind == .line || found.kind == .block {
      blank.writing = Self.writing(in: found)
    }
    return blank
  }

  /// The same place has the same name each time, whatever else is found on the page.
  private static func id(of blank: Blank, on page: Page) -> String {
    let kind = BlankName.Kind(rawValue: blank.kind.rawValue) ?? .line
    return BlankName(kind, at: CGPoint(x: blank.rect.midX, y: blank.rect.midY), isStraight: page.hasOriginal).text
  }

  /// Where the lines of writing are. Everything is measured along and across the way the writing runs.
  private static func writing(in blank: Blank) -> FormBlank.Writing? {
    let isOnItsSide = Int((blank.angle / (.pi / 2)).rounded()) % 2 != 0
    let height = isOnItsSide ? blank.rect.width : blank.rect.height
    guard let first = blank.baselines.first, let last = blank.baselines.last else { return nil }
    if blank.kind == .line, !blank.isRuled { return FormBlank.Writing(inRoom: height) }
    if blank.kind == .block, !blank.isRuled {
      // An open box is written in from the top, with as many lines as it takes.
      let size = min(blank.textSize, 13)
      let pitch = size * 1.5
      let rows = max(Int((height - size * 0.7) / pitch), 1)
      return FormBlank.Writing(
        size: size, rows: rows, pitch: pitch, foot: max(height - size * 1.2 - pitch * CGFloat(rows - 1), 2))
    }
    func over(_ line: Blank.Baseline) -> CGFloat {
      let across = (line.start.x + line.end.x) / 2 - blank.rect.midX
      let up = (line.start.y + line.end.y) / 2 - blank.rect.midY
      return height / 2 - across * sin(blank.angle) + up * cos(blank.angle)
    }
    let rows = blank.baselines.count
    // On a single line letters may be as large as the room over it allows.
    let size = rows == 1 ? max(blank.textSize, FormBlank.Writing.largest(overLine: height)) : blank.textSize
    return FormBlank.Writing(
      size: size, rows: rows, pitch: rows > 1 ? (over(first) - over(last)) / CGFloat(rows - 1) : 0,
      foot: max(over(last), 0) + (blank.isRuled ? 2.4 : 0))
  }

  private static func name(of blank: Blank) -> String {
    let words = Words.current.blanks
    return switch blank.kind {
    case .signature: words.signature
    case .tick: words.box
    case .line, .block, .comb: words.line
    }
  }

  /// *Sign within border* and *Sign here*. But *Signed at* asks for a place, and *Sign up for news* for nothing.
  private static func saysToSign(_ label: String) -> Bool {
    let words = label.lowercased().split { !$0.isLetter }.map(String.init)
    guard words.first == "sign", words.count <= 7 else { return false }
    return words.count == 1
      || ["here", "within", "in", "inside", "on", "above", "below", "your", "and"].contains(words[1])
  }

  private static func asksForCityAndPostcode(_ label: String) -> Bool {
    let words = Set(label.lowercased().split { !$0.isLetter }.map(String.init))
    return !words.isDisjoint(with: ["city", "town", "ort", "stadt", "ville", "ciudad", "plaats"])
      && !words.isDisjoint(with: ["zip", "postcode", "postal", "postleitzahl", "plz", "cp"])
  }

  private static func detail(for purpose: Blank.Purpose?, label: String) -> DetailKind? {
    // *Name/Nom* is the whole name in two languages, though *Nom* alone can be the last one.
    let words = Set(label.lowercased().split { !$0.isLetter }.map(String.init))
    if purpose == .familyName || purpose == .givenName, words.contains("name"),
      words.isDisjoint(with: ["last", "family", "first", "given", "sur", "middle", "maiden", "famille"])
    {
      return .name
    }
    return switch purpose {
    case .name: .name
    case .phone: .phone
    case .email: .email
    case .address: .address
    case .city: .city
    case .postcode: .postcode
    case .dateOfBirth: .birthDate
    case .givenName: .givenName
    case .familyName: .familyName
    case .date, .signature, nil: nil
    }
  }
}

extension [FormBlank] {
  /// These with others among them that the reader of the page didn't see. Where it went along the rows, all are in rows
  /// again. Where it knew better, such as one column after the other, each of the others comes after the blank that it
  /// stands beside or below, and everything else stays as it was.
  func joined(by others: [FormBlank], leaning lean: CGFloat) -> [FormBlank] {
    if inRows(leaning: lean).map(\.id) == map(\.id) { return (self + others).inRows(leaning: lean) }
    var all = self
    for other in others.inRows(leaning: lean) {
      func height(_ blank: FormBlank) -> CGFloat { blank.area.midY - (blank.area.midX - other.area.midX) * tan(lean) }
      let beside = all.indices.filter {
        abs(height(all[$0]) - other.area.midY) <= 7 && all[$0].area.maxX <= other.area.minX + 2
      }.max { all[$0].area.maxX < all[$1].area.maxX }
      let above = all.indices.filter {
        height(all[$0]) > other.area.midY
          && Swift.min(all[$0].area.maxX, other.area.maxX) > Swift.max(all[$0].area.minX, other.area.minX)
      }.min { height(all[$0]) < height(all[$1]) }
      all.insert(other, at: (beside ?? above).map { $0 + 1 } ?? 0)
    }
    return all
  }

  /// From the top down, and from left to right where several stand on one line.
  ///
  /// - Parameter lean: How far the lines of the page rise, in radians. On a crooked scan the right end of a line is higher
  ///   than its left one, and would come first.
  func inRows(leaning lean: CGFloat) -> [FormBlank] {
    let level = map { blank in (blank: blank, height: blank.area.midY - blank.area.midX * tan(lean)) }
      .sorted { $0.height > $1.height }
    var rows: [[(blank: FormBlank, height: CGFloat)]] = []
    for item in level {
      if let first = rows.last?.first, first.height - item.height <= 7 {
        rows[rows.count - 1].append(item)
      } else {
        rows.append([item])
      }
    }
    return rows.flatMap { $0.map(\.blank).sorted { $0.area.minX < $1.area.minX } }
  }
}
