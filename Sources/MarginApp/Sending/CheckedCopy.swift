import FormReading
import Foundation
import MarginCore
import MarginUI

/// A finished copy that was read back and is what was asked for.
///
/// Nothing but `make` can create one, and saving and sharing take nothing else. So there is no way
/// to let a copy out that the last look hasn't passed.
public struct CheckedCopy: Identifiable, Sendable {
  public let id = UUID()
  public let data: Data
  /// It calls the pages by their numbers in the document.
  public let report: CopyReport
  public let pages: [Page]
  /// What was hidden in the document when this was made. Whoever gives the copy a name asks it for one.
  public let hidden: Hidden

  private init(data: Data, report: CopyReport, pages: [Page], hidden: Hidden) {
    self.data = data
    self.report = report
    self.pages = pages
    self.hidden = hidden
  }

  /// What is blacked out in the document and can still be read in this copy. Whoever lets it out has to ask first.
  var stillSays: [CopyReport.Words] { report.alsoWritten }

  /// Whether this is what somebody would get who asked for the same pages now.
  func isStill(in packet: Packet, as pages: [Page]) -> Bool {
    self.pages.showTheSame(as: pages) && hidden.isStill(in: packet)
  }

  /// Not more: each of them has up to eight threads for its pages, and macOS gives no more than 64 to all queues of an app.
  /// With five or six at once none was ever ready.
  private static let threads = OwnThreads("Copies", atOnce: 3)

  /// Does something in which copies are made, and stops when its task is cancelled. Whoever makes a copy waits for all of
  /// its pages, so that belongs on threads of its own and never on those that tasks run on.
  static func apart<Made: Sendable>(_ work: @escaping @Sendable () throws -> Made) async throws -> Made {
    try await threads.run { isCancelled in try Stopping.asking(isCancelled, work) }
  }

  /// Makes the copy and looks at it, or throws. The app calls it in `apart`, and it stops when that is cancelled.
  ///
  /// - Parameters:
  ///   - numbers: What is written under the pages in the window, if these are only some of them.
  ///     Everything that is said about the copy calls them by these, also what went wrong.
  ///   - hidden: What is blacked out in the whole document, and where these pages say it, as `PageReading.hidden` works
  ///     it out. Wherever it can still be read is said in `stillSays`.
  ///   - progress: Called after each page, on the same thread.
  public static func make(
    of pages: [Page], numbered numbers: [Int]? = nil, blanks: [MarginCore.LastLook.Blank] = [],
    hidden: Hidden, reader: any WordReader = VisionReader(),
    progress: @escaping (LookProgress.Step, _ part: Double) -> Void = { _, _ in }
  ) throws -> CheckedCopy {
    let numbers = numbers ?? Array(1...max(pages.count, 1))
    do {
      let data = try Export.data(for: pages, searchableWith: reader) { progress(.making, $0) }
      let request = MarginCore.LastLook.Request(
        pages: pages, blanks: blanks, isSearchable: Export.hasPictures(pages), hidden: hidden)
      let report = try MarginCore.LastLook.report(on: data, for: request) { progress(.reading, $0) }
      return CheckedCopy(data: data, report: report.counted(as: numbers), pages: pages, hidden: hidden)
    } catch let mismatch as CopyMismatch {
      throw mismatch.counted(as: numbers)
    } catch let problem as Problem {
      throw problem.counted(as: numbers)
    }
  }
}
