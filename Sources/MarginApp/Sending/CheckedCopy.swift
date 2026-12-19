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

  private init(data: Data, report: CopyReport, pages: [Page]) {
    self.data = data
    self.report = report
    self.pages = pages
  }

  /// Makes the copy and looks at it, or throws. It belongs away from the main thread and stops when
  /// its task is cancelled.
  ///
  /// - Parameters:
  ///   - numbers: What is written under the pages in the window, if these are only some of them.
  ///     Everything that is said about the copy calls them by these, also what went wrong.
  ///   - places: Where words that are blacked out are written as well. They are said in the report.
  ///     Without them, such a copy isn't made at all.
  ///   - progress: Called now and then on the same thread, if it takes a while.
  public static func make(
    of pages: [Page], numbered numbers: [Int]? = nil, blanks: [MarginCore.LastLook.Blank] = [],
    places: [MarginCore.LastLook.Place] = [], reader: any WordReader = VisionReader(),
    progress: @escaping (LookProgress) -> Void = { _ in }
  ) throws -> CheckedCopy {
    let numbers = numbers ?? Array(1...max(pages.count, 1))
    var saidAt = ContinuousClock.now
    func say(_ part: Double, isReading: Bool) {
      // A short document is finished before the first one, and nobody can read more of them.
      guard saidAt.duration(to: .now) > .milliseconds(300) else { return }
      saidAt = .now
      let page = Int((part * Double(pages.count)).rounded())
      progress(LookProgress(page: page, of: pages.count, isReading: isReading))
    }
    do {
      let data = try Export.data(for: pages, searchableWith: reader) { say($0, isReading: false) }
      let request = MarginCore.LastLook.Request(
        pages: pages, blanks: blanks, isSearchable: Export.isPicturesOnly(pages), places: places)
      let report = try MarginCore.LastLook.report(on: data, for: request) { say($0, isReading: true) }
      return CheckedCopy(data: data, report: report.counted(as: numbers), pages: pages)
    } catch let mismatch as CopyMismatch {
      throw mismatch.counted(as: numbers)
    } catch let problem as Problem {
      throw problem.counted(as: numbers)
    }
  }
}
