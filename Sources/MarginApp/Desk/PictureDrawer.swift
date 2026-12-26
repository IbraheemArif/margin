import CoreGraphics
import Foundation
import MarginCore
import os

/// A small picture of a page.
struct SmallPicture: Sendable {
  /// What the page looked like, and which change to it this is from.
  var look: Page.Look
  var version: Int
  /// How wide it was asked for, in pixels.
  var width: Int
  /// Without marks, and as it is printed, also while the paper is dark.
  var sheet: Sheet
  /// What is shown: with them.
  var marked: CGImage

  struct Sheet: Sendable {
    /// What is seen of the page among the small ones.
    var shown: CGImage
    /// All of it. For nearly every page that is the same picture.
    var whole: CGImage
  }

  var bytes: Int {
    var seen: Set<ObjectIdentifier> = []
    return [sheet.shown, sheet.whole, marked].reduce(0) {
      seen.insert(ObjectIdentifier($1)).inserted ? $0 + $1.bytesPerRow * $1.height : $0
    }
  }
}

/// Draws small pictures away from the main thread, always the one that matters most next. What is asked for takes the
/// place of everything that was asked for before and isn't begun yet.
final class PictureDrawer: Sendable {
  struct Job: Sendable {
    var page: Page
    var version: Int
    var width: Int
    /// If only its marks are to be drawn again.
    var sheet: SmallPicture.Sheet?
    var isDark = false
  }

  struct Drawn: Sendable {
    var sharp: SmallPicture
    var tiny: SmallPicture
  }

  private struct State {
    /// The next one is the last.
    var jobs: [Job] = []
    /// Begun, and not handed over yet.
    var underWay: [Job] = []
    var threads = 0
  }

  private let state = OSAllocatedUnfairLock(initialState: State())
  /// The pages on the desk are drawn at the same time, and matter more.
  private static let threads = 2
  /// Nil if a page can't be drawn.
  @MainActor var onDrawn: (Job, Drawn?) -> Void = { _, _ in }

  @MainActor init() {}

  /// - Parameter jobs: The one that matters most first.
  func draw(_ jobs: [Job]) {
    let more = state.withLock { state in
      state.jobs = jobs.reversed().filter { job in !state.underWay.contains { $0.isSame(as: job) } }
      let more = max(min(Self.threads - state.threads, state.jobs.count), 0)
      state.threads += more
      return more
    }
    for _ in 0..<more { DispatchQueue.global(qos: .userInitiated).async { self.work() } }
  }

  private func next() -> Job? {
    state.withLock { state in
      guard let job = state.jobs.popLast() else {
        state.threads -= 1
        return nil
      }
      state.underWay.append(job)
      return job
    }
  }

  private func work() {
    while let job = next() {
      let drawn = autoreleasepool { Self.drawn(job) }
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          self.state.withLock { state in state.underWay.removeAll { $0.isSame(as: job) } }
          self.onDrawn(job, drawn)
        }
      }
    }
  }

  static func drawn(_ job: Job) -> Drawn? {
    guard let sheet = job.sheet ?? PagePainter.sheet(of: job.page, width: job.width),
      let shown = PagePainter.tiny(sheet.shown),
      let whole = sheet.whole === sheet.shown ? shown : PagePainter.tiny(sheet.whole)
    else { return nil }
    func picture(_ sheet: SmallPicture.Sheet, _ width: Int) -> SmallPicture {
      // The marks get dark together with the paper, as on the desk. Black letters drawn on dark paper couldn't be seen.
      let marked = PagePainter.marked(sheet.shown, with: job.page)
      return SmallPicture(
        look: job.page.look, version: job.version, width: width, sheet: sheet,
        marked: job.isDark ? DarkPaper.dark(marked) : marked)
    }
    return Drawn(
      sharp: picture(sheet, job.width),
      tiny: picture(SmallPicture.Sheet(shown: shown, whole: whole), PagePainter.tinyWidth))
  }
}

extension PictureDrawer.Job {
  fileprivate func isSame(as other: Self) -> Bool {
    page.id == other.page.id && version == other.version && width == other.width
  }
}
