import AppKit
import MarginUI
import PrivateStore

// What opens under *Saved* in the title bar.

extension DocumentWindowController {
  /// The same once the disk has said whether the original is still there. If it takes longer than anybody would wait for
  /// a menu, nothing is said about the original, as if nobody could look at it.
  func standingLinesNow() async -> [StandingLine] {
    guard let file = model?.file, file.contents == nil else { return standingLines() }
    let original = await finished(within: .milliseconds(200)) { await FileVersion.now(of: file.url) }
    return standingLines(original: original ?? nil)
  }

  /// - Parameter original: The file as it is now on its disk. Nil if nobody could look.
  func standingLines(original: FileVersion? = nil, now: Date = .now) -> [StandingLine] {
    guard let model else { return [] }
    let words = Words.current.standing
    let file = model.file
    var lines: [StandingLine] = []
    if let said = howItStands(model.saver, now) { lines.append(.note(said)) }
    // Only something that is known can be tried again. A newer version of the app will still be missing then.
    if !model.saver.lasts, let problem = engines.keeper.problem, problem as? StoreProblem != .madeByNewerVersion {
      lines.append(.command(Words.current.bar.tryAgain) { [weak self] in self?.engines.keeper.openStore(.explain) })
    }
    // Dropped without a file of its own, there is no original on this Mac. And if another app has changed the file since,
    // nobody can say that it is as it was.
    if let original, original == file.version { lines.append(.note(words.isUnchanged(!file.isPhoto))) }
    lines.append(.divider)
    if original != nil { lines.append(.command(words.showOriginal) { model.onReveal(file.url) }) }
    if let folder = Settled.finished.folder {
      lines.append(.command(words.showFolder(folder.name)) { [weak self] in self?.showFolder() })
    }
    lines.append(.command(Words.current.finished.menu) { [weak self] in self?.onSettings(.finished) })
    // Dimmed, and not gone, while there is nothing to go back from: it is always in the same place.
    let revert = Words.current.reverting.command
    lines += [.divider, model.canRevert ? .command(revert) { [weak model] in model?.askToRevert() } : .note(revert)]
    let earlier = model.earlier
    if !earlier.isEmpty { lines.append(.list(words.earlier, Self.lines(for: earlier, in: model))) }
    if model.saver.document != nil {
      lines += [
        .divider, .command(words.forget) { [weak self] in self?.forgetDocument(nil) },
      ]
    }
    return lines
  }

  /// Other work on this PDF, each with its date.
  private static func lines(for works: [EarlierWork], in model: DocumentModel) -> [StandingLine] {
    zip(works, works.moments()).map { work, moment in .command(moment) { [weak model] in model?.goBack(to: work) } }
  }

  /// The same in the menu bar, where it can be found in a window that has no room for *Saved*.
  func fillEarlier(_ menu: NSMenu) {
    guard let model, model.sheet == nil, state.forgetting == nil else { return }
    for (work, moment) in zip(model.earlier, model.earlier.moments()) {
      menu.add(moment) { [weak model] in model?.goBack(to: work) }
    }
  }

  /// When it was saved, or why it isn't.
  private func howItStands(_ saver: Saver, _ now: Date) -> String? {
    let words = Words.current.standing
    if !saver.lasts {
      return engines.keeper.problem.map(Notice.reason) ?? words.notOpenYet
    }
    if let problem = saver.problem { return Notice.reason(for: problem) }
    guard let savedAt = saver.savedAt else { return nil }
    return saver.standing == .kept ? words.savedAt(savedAt, now) : words.lastSavedAt(savedAt, now)
  }

  private func showFolder() {
    Task {
      let name = Settled.finished.folder?.name
      if let folder = await Settled.finished.look() {
        model?.onReveal(folder)
      } else if let name {
        let gone = Words.current.finished.gone(name)
        model?.say(gone.title, gone.detail, kind: .problem, id: "folder")
      }
    }
  }
}
