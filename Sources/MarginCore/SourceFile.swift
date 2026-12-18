import Foundation
import PDFKit

/// Every PDF is treated as hostile, so each number here is a ceiling on what one can ask for.
public enum Limits {
  public static let fileBytes = 500_000_000
  public static let pages = 500
  /// The PDF format's own ceiling for a page side, in points: 200 inches.
  public static let pageSide: CGFloat = 14_400
  public static let pageOffset: CGFloat = 1_000_000

  public static let blackoutPages = 100
  public static let blackoutPixelsPerPoint: CGFloat = 2
  public static let blackoutSidePixels = 12_000
  public static let blackoutPagePixels = 20_000_000
}

/// A PDF as it was at the moment it was opened.
///
/// The bytes are read once and kept in memory. If the file changes on disk afterwards, what gets
/// exported is still what was on screen.
public final class SourceFile {
  public let url: URL
  let identity: FileIdentity?
  let pages: [Page]
  private let document: PDFDocument

  public init(opening url: URL) throws {
    let facts = try url.resolvingSymlinksInPath()
      .resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
    guard facts.isRegularFile == true, let size = facts.fileSize else { throw Problem.unreadable }
    guard size <= Limits.fileBytes else { throw Problem.fileTooLarge }

    guard let document = PDFDocument(data: try Data(contentsOf: url)) else {
      throw Problem.unreadable
    }
    guard !document.isLocked else { throw Problem.locked }
    // A copy is drawn from scratch and would carry none of these restrictions, so a file that has
    // them is turned away instead of being quietly freed of them.
    guard
      document.allowsDocumentChanges, document.allowsDocumentAssembly, document.allowsCopying,
      document.allowsCommenting
    else { throw Problem.restricted }
    guard document.pageCount > 0 else { throw Problem.unreadable }
    guard document.pageCount <= Limits.pages else { throw Problem.tooManyPages }

    self.url = url
    self.identity = FileIdentity(url)
    self.document = document
    self.pages = try (0..<document.pageCount).map { index in
      guard let page = document.page(at: index).flatMap({ Page($0, in: document) }) else {
        throw Problem.unusablePage(index + 1)
      }
      return page
    }
  }

  /// Whether saving to `destination` would replace this file, by whatever name it goes.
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
