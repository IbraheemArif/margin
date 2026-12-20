import Foundation
import MarginUI
import PrivateStore

/// A made-up form, so that whoever opens the app for the first time has something harmless to try it on.
///
/// The app draws it when it is first asked for. From then on it is a file like any other, and it is never written again:
/// the work that was done on it belongs to exactly this file.
public struct PracticeForm: Sendable {
  let file: URL

  /// - Parameter folder: One that is only for this. The app has it in its own part of the Mac. Without one it lies with
  ///   what macOS clears away by itself.
  public init(in folder: URL = .temporaryDirectory.appending(path: "Practice")) {
    // The same in every language, or the work would stay behind when someone changes theirs.
    file = folder.appending(path: "Practice form.pdf")
  }

  func writeIfMissing() throws {
    let files = FileManager.default
    guard !files.fileExists(atPath: file.path) else { return }
    try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try PracticePage.pdf(Words.current.practice).write(to: file, options: .atomic)
  }

  func delete() throws(StoreProblem) {
    guard unlink(file.path) != 0, errno != ENOENT else { return }
    throw .diskFailed(errno)
  }
}
