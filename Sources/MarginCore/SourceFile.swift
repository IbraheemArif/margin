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
  let identity: FileIdentity?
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
    identity = FileIdentity(url)
    digest = ContentDigest(of: data)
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

  /// Its pages, unmarked, each with an identity of its own: the same file can be added twice.
  var pages: [Page] { faces.indices.map { Page(Sheet(self, page: $0)) } }

  /// Lends out a page as PDFKit knows it, for reading its text or finding its blanks. Nothing else
  /// uses it meanwhile. It must not be kept, changed or handed to another thread.
  ///
  /// Its measurements are the file's own. `Page.fromFile` turns them into the ones used here.
  public func withPage<Result>(_ index: Int, _ work: (PDFPage) throws -> Result) rethrows -> Result? {
    guard faces.indices.contains(index) else { return nil }
    return try readers.use { document in try document.page(at: index).map(work) } ?? nil
  }

  /// Whether `destination` is this file, by whatever name it goes.
  public func isSameFile(as destination: URL) -> Bool {
    Original(url: url, identity: identity).isSameFile(as: destination)
  }

  /// Nobody knows where a file is that was added before the work was brought back, if it isn't where it
  /// was. Then what is in it says that it is this one.
  func hasMoved(to destination: URL) -> Bool {
    let destination = destination.resolvingSymlinksInPath()
    guard identity == nil,
      (try? destination.resourceValues(forKeys: [.fileSizeKey]).fileSize) == contents.count
    else { return false }
    return (try? Data(contentsOf: destination)).map { ContentDigest(of: $0) } == digest
  }
}

/// A file that was opened or added, and must never be written to.
struct Original: Sendable {
  let url: URL
  /// What it was when it was opened.
  let identity: FileIdentity?

  init(url: URL, identity: FileIdentity?) {
    self.url = url
    self.identity = identity
  }

  init(_ url: URL) { self.init(url: url, identity: FileIdentity(url)) }

  func isSameFile(as destination: URL) -> Bool {
    // The path is compared as well, because the original may have been moved or deleted since.
    if url.standardizedFileURL.resolvingSymlinksInPath().path
      == destination.standardizedFileURL.resolvingSymlinksInPath().path
    {
      return true
    }
    guard let target = FileIdentity(destination) else { return false }
    // Another app may have replaced the file since it was opened, which gives it a new identity.
    return target == identity || target == FileIdentity(url)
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
    /// How often it was lent out.
    var uses = 0
  }

  let data: Data
  private let password: String?
  private let lock = NSLock()
  private var idle: [Reader]
  private static let mostIdle = 3
  /// A document remembers every page it was asked about, and the text of one page alone can take
  /// half a megabyte. Opening the bytes again takes about a millisecond, so after this many uses it
  /// is let go, with all it remembers.
  private static let mostUses = 24

  init(_ document: PDFDocument, of data: Data, password: String?) {
    self.data = data
    self.password = password
    idle = [Reader(document: document)]
  }

  /// Returns nil if the bytes can't be opened once more, which only a lack of memory can cause.
  func use<Result>(_ work: (PDFDocument) throws -> Result) rethrows -> Result? {
    let free = lock.withLock { idle.popLast() }
    guard var reader = free ?? another().map({ Reader(document: $0) }) else { return nil }
    defer {
      reader.uses += 1
      if reader.uses < Self.mostUses {
        lock.withLock { if idle.count < Self.mostIdle { idle.append(reader) } }
      }
    }
    return try autoreleasepool { try work(reader.document) }
  }

  private func another() -> PDFDocument? {
    guard let document = PDFDocument(data: data) else { return nil }
    if document.isLocked, let password { document.unlock(withPassword: password) }
    return document.isLocked ? nil : document
  }
}

/// The file itself rather than its name, so links and different capitals can't hide a match.
struct FileIdentity: Equatable {
  private let device: dev_t
  private let inode: ino_t

  init?(_ url: URL) {
    var facts = stat()
    guard stat(url.path, &facts) == 0 else { return nil }
    device = facts.st_dev
    inode = facts.st_ino
  }
}
