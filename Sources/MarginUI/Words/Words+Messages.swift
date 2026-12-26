import Foundation

// What is said while something takes a while, and when it is done or was stopped.

extension Words.Pages {
  /// One of several files is being read.
  public var addingOne: @Sendable (_ file: String, _ number: Int, _ count: Int) -> String {
    { "Adding “\($0)”, \($1) of \($2)" }
  }

  /// Files were added where nobody looks just now.
  ///
  /// - Parameter page: The number of the one before them, or 0.
  public var added: @Sendable (_ count: Int, _ page: Int) -> String {
    { count, page in
      let pages = count == 1 ? "1 page" : "\(count) pages"
      return page == 0 ? "\(pages) added at the beginning." : "\(pages) added after page \(page)."
    }
  }

  /// Goes to what was added.
  public var showAdded: String { "Show" }

  /// Somebody had enough of waiting for the pages to be straightened.
  public var stopped: @Sendable (_ straight: Int) -> String {
    { $0 == 1 ? "Stopped. 1 page is straight now." : "Stopped. \($0) pages are straight now." }
  }
}

extension Words.Splitting {
  /// Something that is blacked out stands uncovered in one of the files that would be made.
  ///
  /// - Parameters:
  ///   - names: What it is.
  ///   - pages: By the numbers that are written under them.
  public var canStillBeRead: @Sendable (_ names: [String], _ pages: [Int]) -> String {
    { "\(Words.names($0)) can still be read on \(Words.list($1))." }
  }

  public var noFileYet: String { "You blacked it out elsewhere. No file was made yet." }
}
