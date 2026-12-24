import CoreGraphics
import Foundation
import ImageIO
import PDFKit

/// Reads a finished copy back, before it is sent.
///
/// It is given the bytes and what was asked for, and opens the bytes afresh. Everything in its
/// report was found in them. What was asked for is only used to know where to look and what must
/// be true, and if something isn't, it throws a `CopyMismatch` and no report. Send nothing then.
///
/// It can't see everything. Text that is covered by a drawing with some detail in it counts as
/// visible, and what a photo shows is for a person to judge.
public enum LastLook {
  /// What the person asked for.
  public struct Request: Sendable {
    /// The pages that were exported, with their marks.
    public var pages: [Page]
    /// The blanks on them that someone found, for saying which are still empty.
    public var blanks: [Blank]
    /// Whether the copy was made with a `WordReader`.
    public var isSearchable: Bool
    /// What is blacked out in the whole document, and everywhere on these pages where it is written. It is found again
    /// there even if whoever reads the picture of a page can't read it.
    public var hidden: Hidden

    public init(pages: [Page], blanks: [Blank] = [], isSearchable: Bool = false, hidden: Hidden) {
      self.pages = pages
      self.blanks = blanks
      self.isSearchable = isSearchable
      self.hidden = hidden
    }
  }

  /// A place to write, as whoever reads forms found it.
  public struct Blank: Equatable, Sendable {
    public var page: Page.ID
    /// Where the answer goes, without the line under it.
    public var area: CGRect
    public var name: String?

    public init(page: Page.ID, area: CGRect, name: String? = nil) {
      self.page = page
      self.area = area
      self.name = name
    }
  }

  /// Like an export, it belongs away from the main thread, reports its progress and can be
  /// cancelled with its task.
  public static func report(
    on copy: Data, for request: Request, progress: ((Double) -> Void)? = nil
  ) throws -> CopyReport {
    try report(on: copy, for: request, threads: SeveralPages.threads, progress: progress)
  }

  /// - Parameter threads: What it says is the same with any number of them.
  static func report(
    on copy: Data, for request: Request, threads: Int, progress: ((Double) -> Void)? = nil
  ) throws -> CopyReport {
    guard let provider = CGDataProvider(data: copy as CFData),
      let drawing = CGPDFDocument(provider), !drawing.isEncrypted,
      let document = PDFDocument(data: copy), !document.isEncrypted
    else { throw CopyMismatch([.unreadable]) }
    guard document.pageCount == request.pages.count, drawing.numberOfPages == document.pageCount
    else {
      throw CopyMismatch([.pageCount(document.pageCount, expected: request.pages.count)])
    }

    var report = CopyReport(pages: document.pageCount, bytes: copy.count)
    report.isPictures = Export.isPicturesOnly(request.pages)
    let (ids, asked) = (Set(request.pages.map(\.id)), LeftPlaces.Asked(request))
    // Black that is cut off, or on a page that isn't in this copy, was meant to hide its words here as well.
    let all = request.hidden.words.map(HeldText.init).filter { !$0.isEmpty }.map { held in
      let isElsewhere = !request.hidden.isBlack(held.original, on: ids)
      return (held: held, places: LeftPlaces(held, in: asked, isElsewhere: isElsewhere))
    }
    let held = all.map(\.held)
    let left = all.filter { !$0.places.isEmpty }
    let missed = Set(all.filter(\.places.isMissed).map(\.held.original))
    let file = CopyFile(copy)
    var findings = look(atFile: file, &report)
    var pageFindings: [CopyMismatch.Finding] = []
    /// How often each page may spell out what was left on it.
    var spelled: [[String: Int]] = []

    // Pages don't depend on each other, and drawing them is what takes the time, so a few are
    // looked at together. Each thread opens the copy for itself: PDFKit isn't made for sharing.
    // PDFKit doesn't tell about words that are cropped off, but they are in the file all the same.
    // By another name, nobody heeds the crop.
    let uncropped = copy.renaming("/CropBox", to: "/NoLimit")
    let lookers = (0..<threads).map { _ in Looker(copy, uncropped: uncropped) }
    let isPictures = report.isPictures
    try SeveralPages.each(of: request.pages.count, threads: threads) { thread, index, _ in
      lookers[thread].look(
        at: index, for: request, held: held, left: left, missed: missed,
        isPictures: isPictures || request.pages[index].isPictureInCopy)
    } take: { index, seen in
      pageFindings += seen.findings
      spelled.append(seen.spelled)
      report.add(seen.report)
      progress?(Double(index + 1) / Double(request.pages.count))
    }
    // Whatever it says in the text of the pages was looked at there. This is for everywhere else.
    let distinct = held.filter(\.isDistinct).map(\.original)
    let contents = distinct.isEmpty ? [] : file.contentsOfPages
    let said = try file.says(
      distinct.map { SoughtWords($0, besides: known($0, spelled, on: contents)) }, threads: threads)
    findings += distinct.filter(said.contains).map { .heldText($0, page: nil) }
    findings += pageFindings
    guard findings.isEmpty else {
      throw CopyMismatch(
        findings,
        held: Dictionary(
          uniqueKeysWithValues: request.hidden.words.map { word in
            let page = request.pages.firstIndex { request.hidden.isBlack(word.text, on: [$0.id]) }
            return (word.text, CopyMismatch.Held(page: page.map { $0 + 1 }, isName: !word.parts.isEmpty))
          }))
    }
    return report
  }

  /// How often the instructions of each page may say something, by the number of their object.
  private static func known(
    _ text: String, _ spelled: [[String: Int]], on contents: [[Int]]
  ) -> [Int: Int] {
    guard spelled.contains(where: { $0[text] ?? 0 > 0 }) else { return [:] }
    let pages = zip(contents, spelled).compactMap { contents, spelled -> (Int, Int)? in
      guard contents.count == 1, let count = spelled[text], count > 0 else { return nil }
      return (contents[0], count)
    }
    // Instructions that two pages share can't say something for only one of them.
    return Dictionary(pages, uniquingKeysWith: { min($0, $1) })
  }

  /// Copies have pages and nothing else, so each of these is something that shouldn't be there.
  private static func look(
    atFile file: CopyFile, _ report: inout CopyReport
  ) -> [CopyMismatch.Finding] {
    var (bookmarks, forms, others) = (0, 0, 0)
    file.forEachDictionary { entries in
      let keys = Set(entries.keys)
      let kind = entries["Subtype"]?.name
      if kind == "Link" || keys.contains("URI") { report.links += 1 }
      if !keys.isDisjoint(with: ["EmbeddedFiles", "EF", "AF"]) || kind == "FileAttachment" {
        report.attachments += 1
      }
      if !keys.isDisjoint(with: ["JS", "JavaScript", "OpenAction", "AA", "Launch", "XFA"])
        || ["JavaScript", "Launch", "SubmitForm"].contains(entries["S"]?.name)
      {
        report.scripts += 1
      }
      if !keys.isDisjoint(with: ["Outlines", "Dests", "PageLabels"]) { bookmarks += 1 }
      if !keys.isDisjoint(with: ["AcroForm", "Annots"]) { forms += 1 }
      if !keys.isDisjoint(with: ["Metadata", "PieceInfo", "OCProperties", "Alternates"]) {
        others += 1
      }
      if kind == "Image", report.isPictures, !keys.isDisjoint(with: ["SMask", "Mask"]) { others += 1 }
    }
    for object in file.objects where object.value["Producer"] != nil {
      guard case .dictionary(let entries) = object.value else { continue }
      report.details = entries.keys.sorted()
    }

    var findings: [CopyMismatch.Finding] = []
    if report.links > 0 { findings.append(.links(report.links)) }
    if report.attachments > 0 { findings.append(.attachments(report.attachments)) }
    if report.scripts > 0 { findings.append(.scripts(report.scripts)) }
    if bookmarks > 0 { findings.append(.bookmarks) }
    if forms > 0 { findings.append(.annotations) }
    let usual: Set = ["CreationDate", "ModDate", "Producer"]
    if others > 0 || !Set(report.details).isSubset(of: usual) { findings.append(.details) }
    if file.hasLaterVersion { findings.append(.otherVersion) }
    if !file.leftovers.isEmpty || (report.isPictures && !file.picturesOfNoPage.isEmpty) {
      findings.append(.leftovers)
    }
    return findings
  }
}

/// Looks at one page after another on a thread of its own.
private final class Looker: @unchecked Sendable {
  /// What it found on one page.
  struct Seen {
    var findings: [CopyMismatch.Finding] = []
    var report = CopyReport(pages: 0, bytes: 0)
    /// How often it may spell out what was left on it. What isn't there isn't in here.
    var spelled: [String: Int] = [:]
  }

  // Only one thread uses it.
  private let copy: Data
  private let uncroppedCopy: Data?
  private var drawing: CGPDFDocument?
  private var document: PDFDocument?
  private var uncropped: PDFDocument?
  private var looks = 0
  /// PDFKit remembers every page it was asked about, with its text. After so many the copy is opened again, and the
  /// memory doesn't grow with the pages.
  private static let mostLooks = 48

  /// `uncropped` is the copy without its crops, if it has any.
  init(_ copy: Data, uncropped bytes: Data?) { (self.copy, uncroppedCopy) = (copy, bytes) }

  private func open() {
    defer { looks += 1 }
    guard looks % Self.mostLooks == 0 else { return }
    drawing = CGDataProvider(data: copy as CFData).flatMap(CGPDFDocument.init)
    document = PDFDocument(data: copy)
    uncropped = uncroppedCopy.map(PDFDocument.init(data:)) ?? document
  }

  func look(
    at index: Int, for request: LastLook.Request, held: [HeldText],
    left: [(held: HeldText, places: LeftPlaces)], missed: Set<String>, isPictures: Bool
  ) -> Seen {
    open()
    let page = request.pages[index]
    guard let copied = document?.page(at: index), let uncut = uncropped?.page(at: index),
      let content = drawing?.page(at: index + 1),
      let look = PageLook(
        copied, uncropped: uncut, content, of: page, number: index + 1, isPictures: isPictures,
        isSearchable: request.isSearchable, left: left)
    else { return Seen(findings: [.unreadable]) }
    var seen = Seen(findings: look.findings(held: held, missed: missed))
    for held in held where held.isDistinct {
      let count = look.spelled(held)
      if count > 0 { seen.spelled[held.original] = count }
    }
    look.describe(&seen.report, blanks: request.blanks.filter { $0.page == page.id }, held: held)
    return seen
  }
}

/// What is in a finished copy. Pages are counted from 1.
public struct CopyReport: Equatable, Sendable {
  public var pages: Int
  public var bytes: Int
  /// Whether every page is a picture, as they are when something is blacked out.
  public var isPictures = false
  /// Pages with words that can be found and selected.
  public var searchablePages: [Int] = []
  /// Pages where a signature can be seen.
  public var signedPages: [Int] = []
  /// The blanks nothing was written in.
  public var blanksLeft: [LastLook.Blank] = []
  /// Black areas that were found to be solid.
  public var blackAreas = 0
  /// Words that are blacked out in one place and can still be read in another, where they were
  /// left.
  public var alsoWritten: [Words] = []
  /// Words that are in the file although nobody sees them, as in the original.
  public var unseenText: [Words] = []
  /// Pages with text that is there to be found and not seen, such as the words of a scan.
  public var pagesWithInvisibleText: [Int] = []
  public var links = 0
  public var attachments = 0
  public var scripts = 0
  /// What the file says about itself: when it was made, and by which version of macOS.
  public var details: [String] = []

  /// Adds what was found on one page.
  fileprivate mutating func add(_ page: CopyReport) {
    searchablePages += page.searchablePages
    signedPages += page.signedPages
    blanksLeft += page.blanksLeft
    blackAreas += page.blackAreas
    alsoWritten += page.alsoWritten
    unseenText += page.unseenText
    pagesWithInvisibleText += page.pagesWithInvisibleText
  }

  public struct Words: Equatable, Sendable {
    public let page: Int
    public let text: String
    /// What the page says of a text that was blacked out, if that isn't all of it.
    public let part: String?

    public init(page: Int, text: String, part: String? = nil) {
      (self.page, self.text, self.part) = (page, text, part)
    }
  }
}

/// The copy isn't what was asked for, and mustn't be sent.
public struct CopyMismatch: LocalizedError, Equatable {
  public enum Finding: Equatable, Sendable {
    case unreadable
    case pageCount(Int, expected: Int)
    case wrongSize(page: Int)
    case wrongPage(Int)
    case notPictures(page: Int)
    /// `page` is nil if it isn't in the text of a page but somewhere else in the file.
    case heldText(String, page: Int?)
    case notBlack(page: Int)
    /// It looks black, but what it covers is still in the picture under it.
    case onlyCovered(page: Int)
    case textAtBlack(page: Int)
    case unexpectedText(page: Int)
    case signatureMissing(page: Int)
    case answerMissing(page: Int)
    case links(Int)
    case attachments(Int)
    case scripts(Int)
    case bookmarks
    case annotations
    case details
    case otherVersion
    case leftovers
  }

  /// What there is to say about words that are blacked out and still in the copy, without saying them.
  struct Held: Equatable {
    /// The page of the copy where they are under black. Nil if that isn't in it.
    let page: Int?
    let isName: Bool
  }

  public let findings: [Finding]
  let held: [String: Held]

  init(_ findings: [Finding], held: [String: Held] = [:]) {
    self.findings = findings
    self.held = held
  }

  /// The one that is told. Of the same words in the file and on a page, the page is where something can be done.
  private var first: Finding? {
    findings.first { if case .heldText(_, page: .some) = $0 { true } else { false } } ?? findings.first
  }

  /// The page that this is about, for showing it.
  public var page: Int? {
    switch first {
    case .heldText(_, let page): page
    case .wrongSize(let page), .wrongPage(let page), .notPictures(let page), .notBlack(let page),
      .onlyCovered(let page),
      .textAtBlack(let page), .unexpectedText(let page), .signatureMissing(let page), .answerMissing(let page):
      page
    case .unreadable, .pageCount, .links, .attachments, .scripts, .bookmarks, .annotations, .details, .otherVersion,
      .leftovers, nil:
      nil
    }
  }

  /// The first thing that was wrong and what can be done about it, in words the window can show.
  ///
  /// It never says what is blacked out. People send pictures of such a message to whoever may help.
  public var errorDescription: String? {
    guard let first else { return nil }
    let rest = findings.count - 1
    let more = rest > 0 ? " \(rest) more thing\(rest == 1 ? " was" : "s were") wrong." : ""
    return words(first) + more + " " + Self.help(first)
  }

  private static func help(_ finding: Finding) -> String {
    switch finding {
    case .heldText(_, page: .some): "Black it out there too, or leave that page out."
    case .wrongSize, .wrongPage, .notPictures, .notBlack, .onlyCovered, .textAtBlack,
      .unexpectedText, .signatureMissing, .answerMissing:
      "Leave that page out, and the others can go."
    case .unreadable, .pageCount, .heldText, .links, .attachments, .scripts, .bookmarks,
      .annotations, .details, .otherVersion, .leftovers:
      "That is a mistake of the app. Report a Security Problem in the Help menu says how to tell the maker in private. "
        + "Don't send the document or a picture of it."
    }
  }

  private func words(_ finding: Finding) -> String {
    switch finding {
    case .unreadable: "The copy can't be opened again."
    case .pageCount(let count, let expected):
      "The copy has \(count) page\(count == 1 ? "" : "s") and should have \(expected)."
    case .wrongSize(let page): "The copy of page \(page) has the wrong size."
    case .wrongPage(let page): "The copy of page \(page) doesn't look like the page."
    case .notPictures(let page):
      "The copy of page \(page) should be a single picture, and there is more on it."
    case .heldText(let text, let page): Self.words(held[text], isNumber: text.contains(where: \.isNumber), on: page)
    case .notBlack(let page): "Something you blacked out on page \(page) isn't solid black."
    case .onlyCovered(let page):
      "Something you blacked out on page \(page) is only covered, and still there underneath."
    case .textAtBlack(let page): "There is text under a black area on page \(page)."
    case .unexpectedText(let page): "The copy of page \(page) has text that can't be seen on it."
    case .signatureMissing(let page): "The signature on page \(page) can't be seen in the copy."
    case .answerMissing(let page): "An answer on page \(page) can't be seen in the copy."
    case .links(let count): "The copy has \(count) link\(count == 1 ? "" : "s") in it."
    case .attachments(let count):
      "The copy has \(count) attached file\(count == 1 ? "" : "s") in it."
    case .scripts(let count): "The copy has \(count) script\(count == 1 ? "" : "s") in it."
    case .bookmarks: "The copy still has bookmarks."
    case .annotations: "The copy still has comments or fields."
    case .details: "The copy has details about the document that shouldn't be there."
    case .otherVersion: "The copy holds more than one version of the document."
    case .leftovers: "The copy holds something that isn't on any page."
    }
  }

  private static func words(_ held: Held?, isNumber: Bool, on page: Int?) -> String {
    let what = isNumber ? "A number" : held?.isName == true ? "A name" : "Something"
    guard let page else { return "\(what) you blacked out is still somewhere in the copy." }
    guard let black = held?.page else {
      return "\(what) you blacked out on another page can still be read on page \(page)."
    }
    return "\(what) you blacked out on page \(black) can still be read on "
      + (black == page ? "the same page." : "page \(page).")
  }
}
