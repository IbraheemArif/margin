import Foundation
import MarginCore
import MarginUI

/// How a document is taken apart.
enum SplitWay: Hashable, Sendable {
  case every(Int)
  /// Where each chapter of the first level begins.
  case chapters
}

/// Some pages that become a file of their own.
struct SplitPart: Equatable {
  let name: String
  let pages: [Page.ID]
}

extension DocumentModel {
  var splitWays: [SplitWay] {
    let count = packet.pages.count
    let chapters = parts(by: .chapters).count > 1 ? [SplitWay.chapters] : []
    return chapters + [1, 2, 5, 10, 20].filter { $0 < count }.map(SplitWay.every)
  }

  func parts(by way: SplitWay) -> [SplitPart] {
    let ids = packet.pages.map(\.id)
    switch way {
    case .every(let size):
      return stride(from: 0, to: ids.count, by: max(size, 1)).map { start in
        let end = min(start + size, ids.count)
        let numbers = end - start == 1 ? "page \(start + 1)" : "pages \(start + 1)-\(end)"
        return SplitPart(name: "\(name), \(numbers)", pages: Array(ids[start..<end]))
      }
    case .chapters:
      let starts = contents.compactMap { item, page -> (Int, String)? in
        guard case .chapter(let level) = item.kind, level == 0, let index = packet.index(of: page) else { return nil }
        return (index, item.title)
      }
      var parts: [SplitPart] = []
      var first = starts.reduce(into: [(Int, String)]()) { all, next in
        // Two chapters that begin on one page can't be parted.
        if all.last?.0 != next.0 { all.append(next) }
      }
      guard !first.isEmpty else { return [] }
      if first[0].0 > 0 { first.insert((0, name), at: 0) }
      for (number, start) in first.enumerated() {
        let end = number + 1 < first.count ? first[number + 1].0 : ids.count
        parts.append(SplitPart(name: "\(number + 1) \(start.1)", pages: Array(ids[start.0..<end])))
      }
      return parts
    }
  }

  private static let splitMessage = "split"
  /// Copies of the parts that are held in memory, in bytes. What goes beyond is made once more when it is written.
  private nonisolated static let mostHeld = 200_000_000

  /// Makes a file of each part in a folder. All of them are made and looked at before the first one is written. What is
  /// blacked out anywhere in the document is looked for in every part, because the parts may go to different people.
  func split(_ way: SplitWay, to folder: URL) {
    // One after another, because there is one message for what becomes of it.
    guard splitting == nil else { return }
    endTyping()
    labels = nil
    splitInQuestion = nil
    say(Words.current.splitting.working, kind: .lasting, id: Self.splitMessage)
    splitting = Task { [weak self] in
      defer { self?.splitting = nil }
      do {
        // Somebody can black something out in the meantime. Then none of the files may be the one from before, and it begins
        // again by itself.
        while let made = try await self?.partsMade(by: way) {
          guard let self, made.isStill(in: packet) else { continue }
          if !made.open.isEmpty { return ask(about: made, to: folder) }
          if try await write(made, to: folder) { return }
        }
      } catch is CancellationError {} catch { self?.couldNotSplit(error) }
    }
  }

  /// A file for each part, made and looked at, and nothing is written yet.
  private func partsMade(by way: SplitWay) async throws -> SplitInQuestion {
    let (pages, packet) = (packet.pages, packet)
    let parts = parts(by: way).map { part in
      Part(
        name: part.name, pages: part.pages.compactMap { page($0) },
        numbers: part.pages.compactMap { packet.index(of: $0) }.map { $0 + 1 })
    }
    let (words, nameless) = (Words.current.splitting, Words.current.look.nameless)
    let hidden = try await engines.pages.hidden(in: packet, leaving: pages)
    var made = SplitInQuestion(way: way, pages: pages, hidden: hidden)
    var bytes = 0
    for (number, part) in parts.enumerated() {
      _ = resay(Self.splitMessage, words.workingOn(number + 1, parts.count), nil, button: nil)
      let (copy, new) = try await aside { () -> (CheckedCopy, PartToWrite) in
        let part = PartToWrite(part, hidden, orElse: nameless)
        return (try part.copy(), part)
      }
      try Task.checkCancellation()
      var ready = new
      if !copy.stillSays.isEmpty { made.open.append(number + 1) }
      bytes += copy.data.count
      if bytes <= Self.mostHeld { ready.data = copy.data }
      made.parts.append(ready)
    }
    return made
  }

  private func ask(about made: SplitInQuestion, to folder: URL) {
    let words = Words.current.splitting
    splitInQuestion = made
    say(
      words.stillSays(made.open), words.nothingYet, kind: .problem, id: Self.splitMessage, button: words.splitAnyway,
      isDanger: true
    ) { [weak self] in
      self?.splitInQuestion = nil
      self?.splitting = Task {
        var isWritten = true
        do { isWritten = try await self?.write(made, to: folder) ?? true } catch is CancellationError {} catch {
          self?.couldNotSplit(error)
        }
        self?.splitting = nil
        if !isWritten { self?.split(made.way, to: folder) }
      }
    }
  }

  /// The question is about pages that aren't there any more like that.
  func followSplitting() {
    guard let asked = splitInQuestion, !asked.isStill(in: packet) else { return }
    splitInQuestion = nil
    unsay(Self.splitMessage)
  }

  /// False if something was blacked out before they had their names. Then there are no files.
  private func write(_ made: SplitInQuestion, to folder: URL) async throws -> Bool {
    let new = try await aside { try Self.files(of: made.parts, in: folder) }
    guard !Task.isCancelled, made.isStill(in: packet) else {
      new.giveUp()
      try Task.checkCancellation()
      return false
    }
    try await aside {
      defer { new.giveUp() }
      try new.finish(ifTaken: .counts)
    }
    unsay(Self.splitMessage)
    let words = Words.current.splitting
    let details = [words.inFolder(folder.lastPathComponent), notes(on: made)].compactMap { $0 }
    say(words.done(made.parts.count), details.joined(separator: " "), id: "splitDone")
    return true
  }

  /// What nobody was asked about, and has to hear all the same: pages that couldn't be looked through, and names that
  /// aren't what somebody expects in the folder.
  private func notes(on made: SplitInQuestion) -> String? {
    let unread = made.hidden.unread(in: made.parts.flatMap(\.pages))
    let isRenamed = made.parts.contains(where: \.isRenamed)
    let notes = [unread.isEmpty ? nil : notRead(unread), isRenamed ? Words.current.splitting.renamed : nil]
    let said = notes.compactMap { $0 }.joined(separator: " ")
    return said.isEmpty ? nil : said
  }

  private func couldNotSplit(_ error: any Error) {
    failedWrites += 1
    unsay(Self.splitMessage)
    say(Words.current.splitting.failed, error.localizedDescription, kind: .problem, id: "splitDone", isDanger: true)
  }

  /// All of them in the folder, and without their names nobody sees them. All will get one or none, and nothing that is
  /// there already is written over.
  nonisolated private static func files(of parts: [PartToWrite], in folder: URL) throws -> NewFiles {
    var new = try NewFiles(in: folder)
    do {
      for part in parts {
        let data = try part.data ?? autoreleasepool { try part.copy().data }
        try Task.checkCancellation()
        try new.add(data, named: Outbox.fileName(for: part.name.text))
      }
      return new
    } catch {
      new.giveUp()
      throw error
    }
  }
}

/// The parts of a document as they were made. If one of them still says something that is blacked out, somebody decides
/// about them.
struct SplitInQuestion {
  let way: SplitWay
  let pages: [Page]
  let hidden: Hidden
  fileprivate var parts: [PartToWrite] = []
  /// The numbers of those that still say something.
  fileprivate var open: [Int] = []

  fileprivate init(way: SplitWay, pages: [Page], hidden: Hidden) {
    (self.way, self.pages, self.hidden) = (way, pages, hidden)
  }

  @MainActor
  func isStill(in packet: Packet) -> Bool { packet.pages.showTheSame(as: pages) && hidden.isStill(in: packet) }
}

/// The pages of a part, before anybody knows what is hidden in the document.
private struct Part: Sendable {
  let name: String
  let pages: [Page]
  /// What is written under them in the window.
  let numbers: [Int]
}

/// A part that becomes a file, with what has to be known to look at its copy.
private struct PartToWrite: Sendable {
  let name: CopyName
  /// The name of the document or of a chapter says something that is blacked out, so the file is called something else.
  let isRenamed: Bool
  let pages: [Page]
  let numbers: [Int]
  let hidden: Hidden
  /// The copy, which has passed the last look. Nil if there were too many to hold all of them.
  var data: Data?

  init(_ part: Part, _ hidden: Hidden, orElse nameless: String) {
    (pages, numbers, self.hidden) = (part.pages, part.numbers, hidden)
    name = hidden.cleaned(part.name, orElse: nameless)
    isRenamed = name.text != part.name
  }

  func copy() throws -> CheckedCopy { try CheckedCopy.make(of: pages, numbered: numbers, hidden: hidden) }
}
