import ExceptionGuard
import Foundation
import PDFKit

/// A PDF as it was at the moment it was opened.
///
/// The bytes are read once and kept in memory. If the file changes on disk afterwards, what gets
/// exported is still what was on screen.
///
/// It can be used from any thread. See `PDFReaders` for how.
public final class SourceFile: Sendable {
  public let url: URL
  public let digest: ContentDigest
  public var pageCount: Int { faces.count }
  /// Where it came from, so that nothing is ever saved over it.
  let original: Original
  let faces: [Sheet.Face]
  /// What the file has that a copy can't carry, and the same for each of its pages.
  let leftBehind: Set<LeftBehind>
  let leftOnPages: [Set<LeftBehind>]
  private let readers: PDFReaders

  /// The bytes of the file as they were read, for keeping a file that was added to a document.
  public var contents: Data { readers.data }

  /// `password` is only used if the file is locked. It is kept in memory while the file is open,
  /// to open the same bytes again for a second thread, and never written anywhere.
  public convenience init(opening url: URL, password: String? = nil) throws {
    let facts = try url.resolvingSymlinksInPath()
      .resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
    guard facts.isRegularFile == true, let size = facts.fileSize else { throw Problem.unreadable }
    guard size <= Limits.fileBytes else { throw Problem.fileTooLarge }

    try self.init(contents: Data(contentsOf: url), from: url, password: password)
  }

  /// Takes bytes that were read before. `url` is where they came from, and nothing is ever saved
  /// there.
  public init(contents data: Data, from url: URL, password: String? = nil) throws {
    guard data.count <= Limits.fileBytes else { throw Problem.fileTooLarge }
    guard let document = PDFDocument(data: data) else { throw Problem.unreadable }
    let isLocked = document.isLocked
    if isLocked {
      guard let password else { throw Problem.locked }
      guard document.unlock(withPassword: password), !document.isLocked else {
        throw Problem.wrongPassword
      }
    }
    // A copy is drawn from scratch and would carry none of these restrictions, so a file that has
    // them is turned away instead of being quietly freed of them. A password that only opens the
    // file doesn't lift them.
    guard
      document.allowsDocumentChanges, document.allowsDocumentAssembly, document.allowsCopying,
      document.allowsCommenting
    else { throw Problem.restricted }
    guard document.pageCount > 0 else { throw Problem.unreadable }
    guard document.pageCount <= Limits.pages else { throw Problem.tooManyPages }

    self.url = url
    digest = ContentDigest(of: data)
    original = Original(url, holding: digest, of: data.count)
    faces = try (0..<document.pageCount).map { index in
      guard let face = document.page(at: index).flatMap(Sheet.Face.init) else {
        throw Problem.unusablePage(index + 1)
      }
      return face
    }
    leftOnPages = (0..<document.pageCount).map { index in
      document.page(at: index)?.pageRef.map(LeftBehind.on) ?? []
    }
    leftBehind = (document.documentRef.map(LeftBehind.of) ?? []).union(isLocked ? [.password] : [])
    readers = PDFReaders(document, of: data, password: password)
  }

  /// The same file with documents of its own, which nobody else draws from.
  func twin() -> SourceFile { SourceFile(twinOf: self) }

  private init(twinOf file: SourceFile) {
    (url, digest, original, faces) = (file.url, file.digest, file.original, file.faces)
    (leftBehind, leftOnPages) = (file.leftBehind, file.leftOnPages)
    readers = PDFReaders(twinOf: file.readers)
  }

  /// Its pages, unmarked, each with an identity of its own: the same file can be added twice.
  var pages: [Page] { faces.indices.map { Page(Sheet(self, page: $0)) } }

  /// Lends out a page as PDFKit knows it, for reading its text or finding its blanks. Nothing else
  /// uses it meanwhile. It must not be kept, changed or handed to another thread.
  ///
  /// Its measurements are the file's own. `Page.fromFile` turns them into the ones used here.
  public func withPage<Result>(_ index: Int, _ work: (PDFPage) throws -> Result) rethrows -> Result? {
    try withLentPage(index) { try work($0.page) }
  }

  /// The same for work that PDFKit may break off: see `LentPage.attempt`.
  public func withLentPage<Result>(_ index: Int, _ work: (LentPage) throws -> Result) rethrows -> Result? {
    guard faces.indices.contains(index) else { return nil }
    return try readers.use(page: index) { document, isSpent in
      guard let page = document.page(at: index) else { return nil }
      let lent = LentPage(page, earlierFailures: readers.failures)
      defer { isSpent = lent.hasFailed }
      return try work(lent)
    } ?? nil
  }
}

/// A page that is lent out, for calls that PDFKit answers with an exception if the file is odd enough.
public final class LentPage {
  public let page: PDFPage
  /// How often that has happened with this file before. PDFKit never lets go of a document it failed on, and one with
  /// its text takes a megabyte, so what isn't really needed shouldn't be tried for ever.
  public let earlierFailures: Int
  private(set) var hasFailed = false

  fileprivate init(_ page: PDFPage, earlierFailures: Int) {
    self.page = page
    self.earlierFailures = earlierFailures
  }

  /// Returns nil if PDFKit threw an exception. `work` should be the one call that may, and nothing else.
  ///
  /// The document is in an unknown state after that, and may hold a lock that nobody opens any more. So it is never
  /// lent out again, and nothing more may be asked of this page: whatever else is needed from it comes first.
  public func attempt<Result>(_ work: (PDFPage) -> Result) -> Result? {
    guard !hasFailed else { return nil }
    var result: Result?
    hasFailed = exceptionThrown { result = work(page) } != nil
    return hasFailed ? nil : result
  }
}

/// Lets several threads draw from one PDF.
///
/// PDFKit's objects are only safe with one thread at a time. A lock would make the window wait for
/// an export to finish its page, so whoever comes while a document is in use gets another one, made
/// from the same bytes.
private final class PDFReaders: @unchecked Sendable {
  private struct Reader {
    let document: PDFDocument
    /// The pages that it was lent out for, and remembers.
    var pages: Set<Int> = []
  }

  let data: Data
  private let password: String?
  private let lock = NSLock()
  private var idle: [Reader]
  private var spent = 0
  /// How many are lent out now, and the most that were at once since nobody had any.
  private var (lent, mostLent) = (0, 0)
  /// So many are kept while nobody asks. As long as more threads take turns, there is one for each of them.
  private static let mostIdle = 3
  /// A document remembers every page it was asked about, and the text of one page alone can take
  /// half a megabyte. Opening the bytes again takes about a millisecond, so after this many pages it
  /// is let go, with all it remembers.
  ///
  /// The same page once more adds nothing. While somebody changes the size of a page it is drawn again and again, and a
  /// form that had to be opened anew on the way would take many times as long for that one picture.
  private static let mostPages = 24

  init(_ document: PDFDocument, of data: Data, password: String?) {
    self.data = data
    self.password = password
    idle = [Reader(document: document)]
  }

  /// It opens the bytes when they are first needed.
  init(twinOf readers: PDFReaders) { (data, password, idle) = (readers.data, readers.password, []) }

  /// How many documents had to be thrown away because PDFKit failed on them.
  var failures: Int { lock.withLock { spent } }

  /// Returns nil if the bytes can't be opened once more, which only a lack of memory can cause.
  ///
  /// `work` sets `isSpent` if the document mustn't be used again. It is let go on this thread then, and the next one
  /// who comes gets a new one.
  ///
  /// - Parameter page: What it is needed for. One that has drawn that page before is quicker than one that hasn't.
  func use<Result>(
    page: Int, _ work: (PDFDocument, _ isSpent: inout Bool) throws -> Result
  ) rethrows -> Result? {
    let free = lock.withLock { () -> Reader? in
      lent += 1
      mostLent = max(mostLent, lent)
      return idle.lastIndex { $0.pages.contains(page) }.map { idle.remove(at: $0) } ?? idle.popLast()
    }
    guard var reader = free ?? another().map({ Reader(document: $0) }) else {
      takeBack(nil)
      return nil
    }
    var isSpent = false
    defer {
      reader.pages.insert(page)
      if isSpent { lock.withLock { spent += 1 } }
      takeBack(isSpent || reader.pages.count >= Self.mostPages ? nil : reader)
    }
    return try autoreleasepool { try work(reader.document, &isSpent) }
  }

  /// - Parameter reader: Nil if that one can't be used again.
  private func takeBack(_ reader: Reader?) {
    let gone = lock.withLock {
      lent -= 1
      if let reader, idle.count < max(mostLent, Self.mostIdle) { idle.append(reader) }
      guard lent == 0 else { return ArraySlice<Reader>() }
      mostLent = 0
      let gone = idle.dropFirst(Self.mostIdle)
      idle.removeLast(gone.count)
      return gone
    }
    // Letting go of a document takes a while, and nobody should wait for the lock that long.
    withExtendedLifetime(gone) {}
  }

  private func another() -> PDFDocument? {
    guard let document = PDFDocument(data: data) else { return nil }
    if document.isLocked, let password { document.unlock(withPassword: password) }
    return document.isLocked ? nil : document
  }
}
