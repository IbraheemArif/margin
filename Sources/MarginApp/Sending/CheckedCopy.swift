import Foundation
import MarginCore

/// A finished copy that was read back and is what was asked for.
///
/// Nothing but `make` can create one, and saving and sharing take nothing else. So there is no way
/// to let a copy out that the last look hasn't passed.
public struct CheckedCopy: Sendable {
  public let data: Data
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
  /// - Parameter places: Where words that are blacked out are written as well. They are said in the
  ///   report. Without them, such a copy isn't made at all.
  public static func make(
    of pages: [Page], blanks: [LastLook.Blank] = [], places: [LastLook.Place] = [],
    reader: any WordReader = VisionReader()
  ) throws -> CheckedCopy {
    let data = try Export.data(for: pages, searchableWith: reader)
    let request = LastLook.Request(
      pages: pages, blanks: blanks, isSearchable: Export.isPicturesOnly(pages), places: places)
    return CheckedCopy(
      data: data, report: try LastLook.report(on: data, for: request), pages: pages)
  }
}
