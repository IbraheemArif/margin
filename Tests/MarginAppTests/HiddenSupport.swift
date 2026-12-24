import CoreGraphics
import CoreText
import Foundation
import MarginUI
import PDFKit
import PrivateStore
import Testing

@testable import MarginApp
@testable import MarginCore

/// One way that something from a document can leave it.
///
/// Whoever adds one to the app adds it here, and the table in `HiddenTests` says what it has to do. In the app itself it
/// can't be forgotten: nothing makes a copy without a `Hidden`, or names one without a `CopyName`, and only a whole
/// `Packet` gives either.
enum WayOut: String, CaseIterable, Sendable {
  case send, share, save, folder, print, somePages, split, dragOut, tryAgain, copyNotes, copyWords
}

/// What somebody hid, and where else it is.
enum HiddenCase: String, CaseIterable, Sendable {
  /// Printed on page 1, where it is black, and printed on page 2.
  case printedName
  /// Typed in margin. on page 1, and printed on page 2.
  case typedNumber
  /// Typed on both.
  case typedOnBoth
  /// The first report: *Black out the same elsewhere and by kind doesn't work correctly*. Each of its words is in
  /// the dictionary.
  case nameOfEverydayWords
  /// The black goes over the whole line, on which the number stands behind its label, in groups.
  case numberWithItsLabel
  /// It goes over a row of a table, with a name of everyday words in the first cell.
  case rowOfATable
  /// Black over the second half of it only.
  case partlyCovered
  /// The page with the black was left out afterwards.
  case leftOutPage
  /// The part of the page with the black was cropped off afterwards.
  case croppedOff
  /// It is a scan that nobody can read which has the black on it.
  case blackOnUnreadPage
  /// Another page couldn't be read.
  case unreadPage
  /// It is black on both pages, and the document is called by it.
  case fileName
  /// The same report, the other half of it: *a common word like "Address" stopped a copy*. It stands on every page.
  case commonWord
  /// A heading in capitals, on every page.
  case heading

  /// What is black.
  var secret: String {
    switch self {
    case .typedNumber, .typedOnBoth, .partlyCovered: "5550104728"
    case .numberWithItsLabel: "4417 1234 5678 9113"
    case .nameOfEverydayWords, .rowOfATable: "Grace Young"
    case .commonWord: "Address"
    case .heading: "RENTAL AGREEMENT"
    default: "Nora Ellis"
    }
  }

  /// What somebody has to be told before page 2 leaves.
  enum Told { case stillWritten, unread, name, nothing }

  var told: Told {
    switch self {
    case .printedName, .typedNumber, .typedOnBoth, .nameOfEverydayWords, .partlyCovered, .leftOutPage, .croppedOff,
      .numberWithItsLabel, .rowOfATable:
      .stillWritten
    case .blackOnUnreadPage, .unreadPage: .unread
    case .fileName: .name
    case .commonWord, .heading: .nothing
    }
  }

  /// What the first line of page 1 says.
  var line: String {
    switch self {
    case .numberWithItsLabel: "Account number: \(secret)"
    case .rowOfATable: "\(secret)               Mathematics               Excellent"
    default: "Let to \(secret) from May"
    }
  }

  /// Whether what is black can be seen on page 1, for somebody who copies words from there.
  var isInSight: Bool { ![.leftOutPage, .croppedOff, .blackOnUnreadPage].contains(self) }
  var isTyped: Bool { [.typedNumber, .typedOnBoth].contains(self) }
}

/// A document of three pages with something hidden in it, and no window.
@MainActor
final class HiddenDesk {
  let folder: URL
  let model: DocumentModel
  let what: HiddenCase
  /// What was handed to the printer, and what the job is called.
  private(set) var printed: [(copy: CheckedCopy, name: String)] = []

  /// The PDF reader of the app, except that one page can't be read.
  struct Reader: PageReading {
    let real = PDFKitReader()
    var fails: Int?
    var canStraighten: Bool { false }

    func words(on page: Page) async throws -> [PageWord] {
      if let fails, page.source?.index == fails { throw PageNotRead() }
      return try await real.words(on: page)
    }
    func search(for text: String, in pages: [Page]) async throws -> FoundWords { FoundWords() }
    func suggestions(in pages: [Page]) async throws -> [HidingSuggestion] { [] }
    func name(for text: String) -> String { real.name(for: text) }
    func straightened(_ page: Page) async throws -> StraightPage? { nil }
  }

  init(_ what: HiddenCase) throws {
    self.what = what
    folder = URL.temporaryDirectory.appending(path: "hidden-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let open = [.fileName, .unreadPage].contains(what) ? "nobody" : what.secret
    let lines = [
      [what.isTyped ? "Number:" : what.line, "The home is kept in good repair"],
      [what == .typedOnBoth ? "Number:" : "Signed for \(open) in spring", "On the first of the month"],
      [what == .heading || what == .commonWord ? "Here is \(what.secret) once more" : "Nothing else is written here"],
    ]
    let file = folder.appending(path: what == .fileName ? "Nora Ellis lease.pdf" : "Lease.pdf")
    try Self.pdf(lines).write(to: file)
    let fails: Int? = what == .blackOnUnreadPage ? 0 : what == .unreadPage ? 2 : nil
    var engines = Engines.real(Keeper(WorkInMemory()))
    engines.pages = Reader(fails: fails)
    model = DocumentModel(
      OpenedDocument(file: try ReadFile(file), found: FoundWork()), engines: engines, person: Person(engines.keeper),
      outbox: Outbox(in: folder.appending(path: "Outbox")))
    model.onPrint = { [weak self] in self?.printed.append(($0, $1.text)) }
    if what.isTyped { model.add(typed, to: page(0).id) }
    if what == .typedOnBoth { model.add(typed, to: page(1).id) }
  }

  func close() async {
    await model.close()
    try? FileManager.default.removeItem(at: folder)
  }

  func page(_ index: Int) -> Page { model.packet.everyPage[index] }

  private var typed: Mark { .text(what.secret, at: CGPoint(x: 220, y: 716), on: page(0), size: 14) }

  /// Words of 12 points, each where it is asked to begin.
  static func pdf(printed: [(String, CGFloat, CGFloat)]) throws -> Data {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    let consumer = try #require(CGDataConsumer(data: data))
    let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
    let font = CTFontCreateWithName("Helvetica" as CFString, 12, nil)
    context.beginPDFPage(nil)
    for (word, x, y) in printed {
      context.textPosition = CGPoint(x: x, y: y)
      CTLineDraw(
        CTLineCreateWithAttributedString(
          NSAttributedString(string: word, attributes: [.init(kCTFontAttributeName as String): font])), context)
    }
    context.endPDFPage()
    context.closePDF()
    return data as Data
  }

  /// Lines of 14 points from the top down.
  static func pdf(_ pages: [[String]]) throws -> Data {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    let consumer = try #require(CGDataConsumer(data: data))
    let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
    let font = CTFontCreateWithName("Helvetica" as CFString, 14, nil)
    for lines in pages {
      context.beginPDFPage(nil)
      for (number, line) in lines.enumerated() {
        let words = NSAttributedString(string: line, attributes: [.init(kCTFontAttributeName as String): font])
        context.textPosition = CGPoint(x: 72, y: 700 - CGFloat(number) * 60)
        CTLineDraw(CTLineCreateWithAttributedString(words), context)
      }
      context.endPDFPage()
    }
    context.closePDF()
    return data as Data
  }

  /// Where a page says it.
  private func area(on index: Int) async throws -> CGRect {
    let places = try await PDFKitReader().places(sameAs: what.secret, in: [page(index)])
    return try #require(places.first, "page \(index + 1) says it").areas.reduce(.null) { $0.union($1) }
  }

  // MARK: Hiding it

  /// Blacks it out on page 1, and does with the page what the case says.
  func hide() async throws {
    var area = try await area(on: 0)
    if [.numberWithItsLabel, .rowOfATable].contains(what) {
      area = CGRect(x: 60, y: area.minY, width: 500, height: area.height)
    }
    if what == .partlyCovered { area = CGRect(x: area.midX, y: area.minY, width: area.width / 2, height: area.height) }
    model.blackOut([Cover(area: area.insetBy(dx: -1, dy: -1))], on: page(0).id)
    #expect(page(0).marks.contains { $0.isBlackout })
    switch what {
    case .leftOutPage: model.holdBack([page(0).id])
    case .croppedOff:
      let id = page(0).id
      _ = model.change { try $0.crop([id: CGRect(x: 0, y: 0, width: 612, height: 660)]) }
      #expect(page(0).marks.isEmpty && page(0).cutOff.count == 1)
    case .fileName, .printedName, .typedNumber, .typedOnBoth, .nameOfEverydayWords, .partlyCovered, .blackOnUnreadPage,
      .unreadPage, .commonWord, .heading, .numberWithItsLabel, .rowOfATable:
      break
    }
    try await settle()
  }

  /// The same is covered on page 2 as well.
  func hideEverywhere() async throws {
    guard what.told == .stillWritten else { return }
    model.blackOut([Cover(area: try await area(on: 1).insetBy(dx: -1, dy: -1))], on: page(1).id)
    try await settle()
  }

  /// Until every page that can be seen was read. One that was left out or cropped meanwhile is read for the copy.
  private func settle() async throws {
    try await until("nothing is read any more") {
      !self.model.unread.keys.contains { self.model.packet.page(with: $0) != nil }
    }
  }

  func until(_ what: String, _ isSo: @escaping () -> Bool) async throws {
    for _ in 0..<1_500 where !isSo() { try await Task.sleep(for: .milliseconds(10)) }
    try #require(isSo(), "waited for: \(what)")
  }
}

/// What came of a way out.
struct Outcome {
  /// Somebody was told, before anything left, that it can still be read.
  var asked = false
  /// Somebody was told that nobody could look on a page.
  var saidUnread = false
  /// Somebody was told what the name says.
  var saidName = false
  /// The copies that have left, and what they are called.
  var copies: [Data] = []
  var names: [String] = []
  /// What lies on the clipboard.
  var text: String?
}

extension Outcome {
  /// Reads the copies with PDFKit, and searches their bytes, also what is compressed in them.
  func says(_ secret: String) -> Bool {
    let letters = HeldText.words(of: secret).joined()
    return copies.contains { copy in
      let words = PDFDocument(data: copy)?.string.map { HeldText.words(of: $0).joined() } ?? letters
      let forms = [String.Encoding.utf8, .utf16BigEndian, .utf16LittleEndian].compactMap { secret.data(using: $0) }
      return words.contains(letters) || forms.contains { copy.range(of: $0) != nil } || CopyFile(copy).contains(secret)
    }
  }
}
