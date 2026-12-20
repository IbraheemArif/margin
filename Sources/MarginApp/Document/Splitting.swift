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

  /// Makes a file of each part, every one of them looked at like any other copy, in a folder.
  func split(_ way: SplitWay, to folder: URL) {
    endTyping()
    let parts = parts(by: way).map { part in (part.name, part.pages.compactMap { page($0) }) }
    let words = Words.current.splitting
    let id = "split"
    say(words.working, kind: .problem, id: id)
    splitting = Task { [weak self, engines] in
      do {
        var made: [(name: String, data: Data)] = []
        for (number, (name, pages)) in parts.enumerated() {
          _ = self?.resay(id, words.workingOn(number + 1, parts.count), nil, button: nil)
          let places = await engines.pages.placesOfHeldWords(on: pages)
          made.append((name, try await aside { try CheckedCopy.make(of: pages, places: places).data }))
        }
        try await aside { [made] in try Self.write(made, to: folder) }
        self?.unsay(id)
        self?.say(words.done(parts.count), words.inFolder(folder.lastPathComponent), id: "splitDone")
      } catch is CancellationError {} catch {
        self?.unsay(id)
        self?.say(words.failed, error.localizedDescription, kind: .problem, id: "splitDone")
      }
    }
  }

  /// Nothing that is there already is written over.
  nonisolated private static func write(_ files: [(name: String, data: Data)], to folder: URL) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for (name, data) in files {
      let plain = Outbox.fileName(for: name)
      var place = folder.appending(path: plain)
      var number = 2
      while FileManager.default.fileExists(atPath: place.path), number < 1_000 {
        place = folder.appending(path: Outbox.fileName(for: name, ending: " \(number)"))
        number += 1
      }
      try data.write(to: place, options: .withoutOverwriting)
    }
  }
}
