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
    takeLabels(asSeen: true)
    splitInQuestion = nil
    makeFiles(way, to: folder)
  }

  /// It stops at once, and nothing of it is in the folder.
  private func saySplitting(_ title: String, _ detail: String? = nil, _ progress: Double? = nil) {
    var notice = Notice.working(title, id: Self.splitMessage, progress: progress) { [weak self] in
      self?.splitting?.cancel()
    }
    notice.message.detail = detail
    show(notice)
  }

  private func makeFiles(_ way: SplitWay, to folder: URL, again: SplitAgain? = nil) {
    saySplitting(Words.current.splitting.working)
    splitting = Task { [weak self] in
      defer { self?.splitting = nil }
      do {
        // Somebody can black something out in the meantime. Then none of the files may be the one from before, and it begins
        // again by itself.
        var again = again
        while let made = try await self?.partsMade(by: way, again: again) {
          guard let self else { return }
          finishLargeStep()
          if made.isStill(in: packetAsAdded) {
            if !made.open.isEmpty { return ask(about: made, to: folder) }
            if try await write(made, to: folder) { return }
          }
          again = made.again(in: packetAsAdded)
        }
      } catch is CancellationError {} catch { self?.couldNotSplit(error) }
    }
  }

  /// A file for each part, made and looked at, and nothing is written yet.
  ///
  /// - Parameter again: Why there were some already that nobody may have.
  private func partsMade(by way: SplitWay, again: SplitAgain?) async throws -> SplitInQuestion {
    // Page numbers or a watermark that somebody is only trying out are in no file.
    let packet = packetAsAdded
    let pages = packet.pages
    let places = Dictionary(uniqueKeysWithValues: pages.enumerated().map { ($1.id, $0) })
    let parts = parts(by: way).map { part in
      let places = part.pages.compactMap { places[$0] }
      return Part(name: part.name, pages: places.map { pages[$0] }, numbers: places.map { $0 + 1 })
    }
    // Pages may have been left out since somebody chose how, and with them all chapters.
    guard parts.count > 1 else { throw OnlyOneFile() }
    let (words, nameless) = (Words.current.splitting, Words.current.look.nameless)
    func sayWorking(on number: Int) {
      let title = again == nil ? words.workingOn(number, parts.count) : words.workingAgain(number, parts.count)
      _ = messages.resay(
        Self.splitMessage, title, again?.why, button: nil, progress: Double(number - 1) / Double(parts.count))
    }
    // Reading the pages can take a while, and until then it would go on saying the last number.
    if again != nil { sayWorking(on: 1) }
    let hidden = try await engines.pages.hidden(in: packet, leaving: pages)
    var made = SplitInQuestion(way: way, packet: packet, hidden: hidden)
    var bytes = 0
    for (number, part) in parts.enumerated() {
      sayWorking(on: number + 1)
      let (copy, new) = try await CheckedCopy.apart { () -> (CheckedCopy, PartToWrite) in
        let part = PartToWrite(part, hidden, orElse: nameless)
        return (try part.copy(), part)
      }
      try Task.checkCancellation()
      var ready = new
      made.open += copy.stillSays
      bytes += copy.data.count
      if bytes <= Self.mostHeld { ready.data = copy.data }
      made.parts.append(ready)
    }
    return made
  }

  private func ask(about made: SplitInQuestion, to folder: URL) {
    let words = Words.current.splitting
    splitInQuestion = made
    let names = Self.different(Set(made.open.map(\.text)))
    // What is only in a picture has no place that anybody could cover for the person.
    let canCover = made.stillToCover(in: packetAsAdded).allSatisfy { !$0.areas.isEmpty }
    var question = Notice(
      Words.Saying(words.canStillBeRead(names, Set(made.open.map(\.page)).sorted()), words.noFileYet),
      id: Self.splitMessage, button: canCover ? Words.current.elsewhere.blackOutAll : nil, other: words.splitAnyway,
      isDanger: true
    ) { [weak self] answer in
      // What was asked to be black meanwhile is black first, and then these may be of how it was before.
      self?.finishLargeStep()
      guard self?.splitInQuestion != nil else { return }
      self?.splitInQuestion = nil
      if answer == .action { self?.blackOutAndSplit(made, to: folder) } else { self?.writeAnyway(made, to: folder) }
    }
    // All of the copies are in it.
    question.onClose = { [weak self] in self?.splitInQuestion = nil }
    show(question)
  }

  /// Covers every place where one of the files would still say it, as one step, and makes the files once more. They are
  /// looked at again, so if anything could still be read it is asked again.
  private func blackOutAndSplit(_ made: SplitInQuestion, to folder: URL) {
    let gesture = Packet.Gesture()
    let isDone = change { packet in
      var covers: [Mark.ID] = []
      for (page, areas) in made.stillToCover(in: packet) {
        for area in areas {
          let cover = Cover(area: area)
          let mark = try black(cover, reason: "The same as elsewhere", on: page, in: &packet, during: gesture)
          if let mark { covers.append(mark) }
        }
      }
      try lookUnder(covers, in: &packet, during: gesture)
    }
    guard isDone else { return }
    makeFiles(made.way, to: folder)
  }

  private func writeAnyway(_ made: SplitInQuestion, to folder: URL) {
    splitting = Task { [weak self] in
      var isWritten = true
      do { isWritten = try await self?.write(made, to: folder) ?? true } catch is CancellationError {} catch {
        self?.couldNotSplit(error)
      }
      self?.splitting = nil
      guard !isWritten, let self else { return }
      makeFiles(made.way, to: folder, again: made.again(in: packetAsAdded))
    }
  }

  /// The question is about pages that aren't there any more like that.
  func followSplitting() {
    guard let asked = splitInQuestion, !asked.isStill(in: packetAsAdded) else { return }
    splitInQuestion = nil
    unsay(Self.splitMessage)
  }

  /// False if something was blacked out before they had their names. Then there are no files.
  private func write(_ made: SplitInQuestion, to folder: URL) async throws -> Bool {
    let new = try await Self.files(of: made.parts, in: folder)
    finishLargeStep()
    guard !Task.isCancelled, made.isStill(in: packetAsAdded) else {
      await Self.giveUp(new)
      try Task.checkCancellation()
      return false
    }
    do {
      try await DiskThreads.run {
        try new.finish(ifTaken: .counts) { made, place in
          try Stopping.check()
          try FileManager.default.moveItem(at: made, to: place)
        }
      }
    } catch {
      await Self.giveUp(new)
      throw error
    }
    unsay(Self.splitMessage)
    let words = Words.current.splitting
    let isRenamed = made.parts.contains(where: \.isRenamed)
    let done = words.done(made.parts.count)
    let details = [words.inFolder(folder.lastPathComponent), isRenamed ? words.renamed : nil].compactMap { $0 }
      .joined(separator: " ")
    let unread = made.hidden.unread(in: made.parts.flatMap(\.pages))
    // One message for both: a problem takes away what only tells something.
    if unread.isEmpty {
      say(done, details, id: Self.notSplit, button: Words.current.finished.show) { [weak self] in
        self?.onReveal(folder)
      }
    } else {
      sayNotRead(unread, done + " " + details)
    }
    return true
  }

  static let notSplit = "splitDone"

  private func couldNotSplit(_ error: any Error) {
    failedWrites += 1
    unsay(Self.splitMessage)
    say(Words.current.splitting.failed, error.localizedDescription, kind: .problem, id: Self.notSplit, isDanger: true)
  }

  /// All of them in the folder, and without their names nobody sees them. All will get one or none, and nothing that is
  /// there already is written over.
  nonisolated private static func files(of parts: [PartToWrite], in folder: URL) async throws -> NewFiles {
    var new = try await DiskThreads.run { try NewFiles(in: folder) }
    do {
      for part in parts {
        // The threads for copies are few, and no disk may hold them.
        let data = if let data = part.data { data } else { try await CheckedCopy.apart { try part.copy().data } }
        new = try await DiskThreads.run { [new] in
          var new = new
          try new.add(data, named: Outbox.fileName(for: part.name.text))
          return new
        }
      }
      return new
    } catch {
      await giveUp(new)
      throw error
    }
  }

  /// Also if whoever wanted them was called off, which is why it is a task of its own.
  nonisolated private static func giveUp(_ files: NewFiles) async {
    try? await Task { try await DiskThreads.run { files.giveUp() } }.value
  }
}

/// So many pages or chapters were left out meanwhile that there is nothing to split.
private struct OnlyOneFile: LocalizedError {
  var errorDescription: String? { Words.current.splitting.onlyOneFile }
}

/// The files are made once more, because those that were ready are of a document that isn't there any more like that.
private struct SplitAgain {
  /// Nil if there is nothing to say about it, such as when the words under some black were only read now.
  let why: String?
}

/// The parts of a document as they were made. If one of them still says something that is blacked out, somebody decides
/// about them.
struct SplitInQuestion {
  let way: SplitWay
  private let pages: [Page]
  private let black: Set<Mark.ID>
  let hidden: Hidden
  fileprivate var parts: [PartToWrite] = []
  /// What can still be read in them, and on which pages of the document.
  fileprivate var open: [CopyReport.Words] = []

  fileprivate init(way: SplitWay, packet: Packet, hidden: Hidden) {
    (self.way, pages, black, self.hidden) = (way, packet.pages, Self.black(in: packet), hidden)
  }

  /// Where it can still be read, for each page that says it. The words of one line are covered together, and what is black
  /// already stays as it is.
  fileprivate func stillToCover(in packet: Packet) -> [(page: Page.ID, areas: [CGRect])] {
    Set(open.map(\.page)).sorted().filter { pages.indices.contains($0 - 1) }.compactMap { number in
      guard let page = packet.page(pages[number - 1].id) else { return nil }
      // What was typed over white can be read, whatever that hides of the print.
      let (all, black) = (page.blackAreas, page.blackoutAreas)
      let typed = page.typed.flatMap(\.words).map(\.area)
      let open = hidden.places(on: [page]).withoutPartsOfOthers.filter { place in
        let isTyped = place.areas.first.map(typed.contains) == true
        return !place.areas.allSatisfy((isTyped ? black : all).hide)
      }
      let areas = open.flatMap { place in
        place.areas.reduce(into: [CGRect]()) { lines, word in
          if let last = lines.last, last.minY < word.midY, last.maxY > word.midY,
            abs(word.minX - last.maxX) < last.height
          {
            lines[lines.count - 1] = last.union(word)
          } else {
            lines.append(word)
          }
        }
      }
      return (page.id, areas.map { Cover.over($0, text: nil).area })
    }
  }

  /// Whether these files may still go out. A mark that was made meanwhile and hides nothing is only missing from them.
  /// Otherwise nobody who goes on working would ever get them.
  func isStill(in packet: Packet) -> Bool { hasSamePages(as: packet) && hidden.isStill(in: packet) }

  /// The same pages in the same order, with the same page numbers and watermark, and white in the same places.
  private func hasSamePages(as packet: Packet) -> Bool {
    packet.pages.count == pages.count
      && zip(packet.pages, pages).allSatisfy {
        $0.id == $1.id && $0.look == $1.look && $0.number == $1.number && $0.watermark == $1.watermark
          && $0.marks.filter(\.isWhiteOut) == $1.marks.filter(\.isWhiteOut)
      }
  }

  /// What was changed since these were made, for whoever waits for the next ones.
  @MainActor
  fileprivate func again(in packet: Packet) -> SplitAgain {
    let words = Words.current.splitting
    if !Self.black(in: packet).isSubset(of: black) { return SplitAgain(why: words.blackedOut) }
    return SplitAgain(why: hasSamePages(as: packet) ? nil : words.pagesChanged)
  }

  private static func black(in packet: Packet) -> Set<Mark.ID> {
    Set(packet.pagesInOrder.flatMap { $0.marks + $0.cutOff }.filter(\.isBlackout).map(\.id))
  }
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
    name = hidden.cleaned(part.name, orElse: nameless, isSeen: false)
    isRenamed = name.text != part.name
  }

  func copy() throws -> CheckedCopy { try CheckedCopy.make(of: pages, numbered: numbers, hidden: hidden) }
}
