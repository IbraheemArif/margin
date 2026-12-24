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
    finishLargeStep()
    endTyping()
    labels = nil
    let pages = packet.pages
    let parts = parts(by: way).map { part in
      PartToWrite(
        name: part.name, pages: part.pages.compactMap { page($0) },
        numbers: part.pages.compactMap { packet.index(of: $0) }.map { $0 + 1 })
    }
    let words = Words.current.splitting
    let (told, held) = (toldPlaces(on: pages), wordsToHide)
    splitInQuestion = nil
    say(words.working, kind: .lasting, id: Self.splitMessage)
    splitting = Task { [weak self, engines] in
      defer { self?.splitting = nil }
      do {
        let places = await engines.pages.placesOfHeldWords(on: pages, covered: held) + told
        var (made, open): ([PartToWrite], [Int]) = ([], [])
        var bytes = 0
        for (number, part) in parts.enumerated() {
          _ = self?.resay(Self.splitMessage, words.workingOn(number + 1, parts.count), nil, button: nil)
          var part = part
          (part.places, part.held) = (places, held)
          let copy = try await aside { [part] in try part.copy() }
          guard !Task.isCancelled, let self else { return }
          // As in the last look of a copy: a word that everybody uses is no reason to stop.
          if copy.report.alsoWritten.contains(where: { self.tells($0.text) }) { open.append(number + 1) }
          bytes += copy.data.count
          if bytes <= Self.mostHeld { part.data = copy.data }
          made.append(part)
        }
        if open.isEmpty {
          await self?.write(made, to: folder)
        } else {
          self?.ask(about: open, in: made, of: pages, to: folder)
        }
      } catch is CancellationError {} catch { self?.couldNotSplit(error) }
    }
  }

  private func ask(about open: [Int], in parts: [PartToWrite], of pages: [Page], to folder: URL) {
    let words = Words.current.splitting
    splitInQuestion = pages
    // Something was changed while they were made, and nobody would expect files of how it was before.
    let isOld = !packet.pages.showTheSame(as: pages)
    say(
      words.stillSays(open), words.nothingYet, kind: .problem, id: Self.splitMessage,
      button: isOld ? nil : words.splitAnyway, isDanger: true
    ) { [weak self] in
      self?.splitInQuestion = nil
      self?.splitting = Task {
        await self?.write(parts, to: folder)
        self?.splitting = nil
      }
    }
  }

  /// The question is about pages that aren't there any more like that.
  func followSplitting() {
    guard let asked = splitInQuestion, !packet.pages.showTheSame(as: asked) else { return }
    splitInQuestion = nil
    unsay(Self.splitMessage)
  }

  private func write(_ parts: [PartToWrite], to folder: URL) async {
    let words = Words.current.splitting
    do {
      try await aside { try Self.write(parts, to: folder) }
      unsay(Self.splitMessage)
      say(words.done(parts.count), words.inFolder(folder.lastPathComponent), id: "splitDone")
    } catch is CancellationError {} catch { couldNotSplit(error) }
  }

  private func couldNotSplit(_ error: any Error) {
    failedWrites += 1
    unsay(Self.splitMessage)
    say(Words.current.splitting.failed, error.localizedDescription, kind: .problem, id: "splitDone", isDanger: true)
  }

  /// All of them or none, and nothing that is there already is written over.
  nonisolated private static func write(_ parts: [PartToWrite], to folder: URL) throws {
    var new = try NewFiles(in: folder)
    defer { new.giveUp() }
    for part in parts {
      let data = try part.data ?? autoreleasepool { try part.copy().data }
      try Task.checkCancellation()
      try new.add(data, named: Outbox.fileName(for: part.name))
    }
    try new.finish(ifTaken: .counts)
  }
}

/// A part that becomes a file, with what has to be known to look at its copy.
private struct PartToWrite: Sendable {
  let name: String
  let pages: [Page]
  /// What is written under them in the window.
  let numbers: [Int]
  /// What is blacked out in the whole document, and where its pages say that.
  var held: [String] = []
  var places: [MarginCore.LastLook.Place] = []
  /// The copy, which has passed the last look. Nil if there were too many to hold all of them.
  var data: Data?

  func copy() throws -> CheckedCopy {
    let ids = Set(pages.map(\.id))
    return try CheckedCopy.make(
      of: pages, numbered: numbers, places: places.filter { ids.contains($0.page) }, heldElsewhere: held)
  }
}
