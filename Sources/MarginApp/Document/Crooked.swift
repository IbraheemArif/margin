import CoreGraphics
import Foundation
import MarginCore
import MarginUI

// Scans that are crooked, and laying them straight.

/// Which pages were looked at for whether they are crooked. `DocumentModel.crooked` has those that are.
struct LeansSeen {
  /// As each of them looked then.
  fileprivate var looked: [Page.ID: Page.Look] = [:]
  /// Those of them that have words, and too few to tell how they lie.
  fileprivate var unclear: Set<Page.ID> = []
  /// Those that somebody wants to have as they are.
  fileprivate var left: [Page.ID: Page.Look] = [:]

  fileprivate func isSeen(_ page: Page) -> Bool { looked[page.id] == page.look }
  fileprivate func isLeft(_ page: Page) -> Bool { left[page.id] == page.look }

  fileprivate mutating func look(at page: Page, isUnclear: Bool = false) {
    looked[page.id] = page.look
    if isUnclear { unclear.insert(page.id) } else { unclear.remove(page.id) }
  }
}

extension DocumentModel {
  /// The words of a page are known now, and with them how far it leans.
  func noteLean(of id: Page.ID) {
    guard engines.pages.canStraighten, let page = page(id), !texts.couldNotRead(page) else { return }
    let lean = engines.pages.lean(of: page)
    let isUnclear = lean == nil && !texts.words(on: page).isEmpty && engines.pages.isScan(page)
    leansSeen.look(at: page, isUnclear: isUnclear)
    let isLeaning = Self.isCrooked(lean) && !leansSeen.isLeft(page)
    // What was known of a page before it was laid straight is true again once somebody takes that back.
    let look = isLeaning ? page.look : page.hasOriginal ? crooked[id] : nil
    guard crooked[id] != look else { return }
    crooked[id] = look
    desk?.handChanged()
  }

  private nonisolated static func isCrooked(_ lean: Double?) -> Bool { abs(lean ?? 0) >= Straightening.least }

  /// Said once beside the top of a page that leans, and not again once it was waved away.
  func crookedFacts(on page: Page) -> [NoteFact] {
    guard isCrooked(page) else { return [] }
    let words = Words.current.pages
    return [
      NoteFact(
        target: .crooked(page.id), title: words.isCrooked, beside: .area(Self.top(of: page), page: page.id),
        isCounted: false,
        own: .offer(words.straighten))
    ]
  }

  /// What it is said beside.
  static func top(of page: Page) -> CGRect {
    CGRect(x: 0, y: page.size.height - 60, width: page.size.width, height: 20)
  }

  private func isCrooked(_ page: Page) -> Bool { crooked[page.id] == page.look }

  func leaveCrooked(_ id: Page.ID) {
    if let page = page(id) { leansSeen.left[id] = page.look }
    crooked[id] = nil
    desk?.handChanged()
  }

  /// Lays pages straight, all of them as one step for undo. One after another, because each is a large picture.
  public func straighten(_ ids: [Page.ID]) { straighten(ids, isEveryPage: false) }

  /// The same for all pages that are crooked, also those that nobody has read yet. Each is looked at when it is its turn.
  func straightenAll() { straighten(packet.pages.map(\.id), isEveryPage: true) }

  /// - Parameter isEveryPage: Nobody chose these pages one by one, so those that lie straight are left as they are.
  private func straighten(_ ids: [Page.ID], isEveryPage: Bool) {
    endTyping()
    straightening?.cancel()
    unsay(Self.straightened)
    let words = Words.current.pages
    let gesture = Packet.Gesture()
    let soFar = SoFar()
    straightening = Task { [engines, weak self] in
      var done: [Page.ID] = []
      var failed: [(page: Page.ID, why: any Error)] = []
      var isOther = false
      for (number, id) in ids.enumerated() {
        guard let page = self?.page(id) else { continue }
        do {
          if isEveryPage {
            guard let self, await mayLieCrooked(page) else { continue }
          }
          guard !Task.isCancelled else { return }
          if ids.count > 2 {
            // How many of all pages are crooked isn't known before the last one.
            let progress = isEveryPage ? words.lookingForCrooked : words.straightening
            self?.sayStraightening(progress(number + 1, ids.count), Double(number) / Double(ids.count), soFar)
          }
          if isEveryPage {
            guard let self, try await liesCrooked(page) else { continue }
          }
          let straight = try await engines.pages.straightened(page)
          let cropped = straight == nil ? nil : try await self?.readWhatWasCroppedOff(page)
          guard !Task.isCancelled, let self, await self.sheetIsClosed() else { return }
          guard let straight else { continue }
          // Someone turned it or took it out meanwhile.
          guard self.page(id)?.look == page.look else {
            isOther = true
            continue
          }
          var problem: (any Error)?
          self.change(moves: true) {
            do {
              if let cropped { $0.learn(from: cropped) }
              try $0.replace(
                id, with: straight.picture, size: straight.size, movingMarksBy: straight.move, during: gesture)
            } catch { problem = error }
          }
          if let page = self.page(id), page.hasBlind { texts.read(page) }
          if let problem {
            failed.append((id, problem))
          } else {
            done.append(id)
            soFar.count += 1
            blankChanges.follow(page, straight.move)
            if let page = self.page(id) { leansSeen.look(at: page) }
          }
        } catch is CancellationError {
          return
        } catch {
          failed.append((id, error is PageNotRead ? NotStraightened.notDrawn : error))
        }
      }
      guard !Task.isCancelled, let self else { return }
      unsay(Self.straightened)
      // One that was taken out meanwhile is of no interest any more.
      let numbers = failed.compactMap { packet.index(of: $0.page) }.map { $0 + 1 }
      let isOnlyUnclear = failed.allSatisfy { $0.why as? NotStraightened == .noLines }
      if !numbers.isEmpty, !(isEveryPage && isOnlyUnclear) {
        // For several it is nearly always the same, and one is enough to know what to do.
        await sayNotStraightened(numbers, failed, beside: done)
      } else if isEveryPage {
        sayAllStraightened(done, unclear: numbers, isOther: isOther || numbers.count < failed.count)
      } else if done.isEmpty {
        if !isOther, failed.isEmpty { say(words.isStraight(ids.count), id: Self.straightened) }
      } else {
        await sayStraightened(done)
      }
    }
  }

  /// How many pages are straight already, for whoever stops it.
  @MainActor private final class SoFar {
    var count = 0
  }

  private func sayStraightening(_ title: String, _ progress: Double, _ soFar: SoFar) {
    guard !messages.resay(Self.straightened, title, nil, button: nil, progress: progress) else { return }
    // With hundreds of pages it takes minutes. What is straight stays.
    show(
      .working(title, id: Self.straightened, progress: progress) { [weak self] in
        self?.straightening?.cancel()
        if soFar.count > 0 { self?.say(Words.current.pages.stopped(soFar.count), id: Self.straightened) }
      })
  }

  // MARK: Pages that nobody has read yet

  /// False if it is known by now that there is nothing to do for a page, or if it has letters of its own, which lie as they
  /// are meant to. Neither takes the time of reading it.
  private func mayLieCrooked(_ page: Page) async -> Bool {
    if isCrooked(page) { return true }
    if leansSeen.isLeft(page) { return false }
    if leansSeen.isSeen(page) { return leansSeen.unclear.contains(page.id) }
    if await Self.isScan(page, engines.pages) { return true }
    leansSeen.look(at: page)
    return false
  }

  /// Reads a page if nobody has. Throws if it can't be told how it lies.
  private func liesCrooked(_ page: Page) async throws -> Bool {
    if isCrooked(page) { return true }
    let words = try await engines.pages.words(on: page)
    let lean = engines.pages.lean(of: page)
    // The empty back of a sheet has nothing on it that could be crooked. Words can, and nobody may take them for straight
    // only because there are too few of them.
    let isUnclear = lean == nil && !words.isEmpty
    if Self.isCrooked(lean) { return true }
    leansSeen.look(at: page, isUnclear: isUnclear)
    if isUnclear { throw NotStraightened.noLines }
    return false
  }

  /// Away from the main thread, because the text of a page has to be read for that.
  private nonisolated static func isScan(_ page: Page, _ reader: any PageReading) async -> Bool { reader.isScan(page) }

  /// Whether every page that could be crooked was looked at, so that a number says something about the document.
  private func knowsEveryLean() async -> Bool {
    let unseen = packet.pages.filter { !leansSeen.isSeen($0) && !isCrooked($0) }
    // Nobody waits longer than a moment for the number.
    guard unseen.count <= Self.mostLookedAt else { return false }
    for page in unseen {
      if await Self.isScan(page, engines.pages) { return false }
      leansSeen.look(at: page)
    }
    return true
  }

  private static let mostLookedAt = 200

  // MARK: What isn't needed on them

  /// Finds what isn't needed on pages that an earlier version has laid straight. It found no blanks on those, so it didn't
  /// write down where they went.
  func followEarlierStraightening() {
    retrace(packet.pages.filter { $0.hasOriginal && blankChanges.ignored[$0.id] != nil }) { model, sheet, straight in
      if let straight { model.blankChanges.follow(sheet, straight.move) }
    }
  }

  /// Shows pages again as they were before they were laid straight.
  func useOriginals(_ ids: [Page.ID]) {
    retrace(ids.compactMap { page($0) }.filter { $0.hasOriginal && blankChanges.ignored[$0.id] != nil }) {
      $0.blankChanges.goBack(to: $1, $2?.moveBack)
    }
    change(moves: true) { packet in
      for id in ids { try packet.restoreOriginal(of: id) }
    }
  }

  /// Lays the sheets under some pages straight once more, only to know where each point goes. That takes a second for each,
  /// away from the main thread, and no page is looked through before it is done. So nobody is asked for what isn't needed.
  private func retrace(_ pages: [Page], _ take: @escaping (DocumentModel, Page, StraightPage?) -> Void) {
    let sheets = pages.compactMap(\.beforeStraightening)
    guard !sheets.isEmpty else { return }
    let before = reading
    reading = Task(priority: .utility) { [engines, weak self] in
      await before?.value
      for sheet in sheets {
        guard !Task.isCancelled else { return }
        let straight = try? await engines.pages.straightened(sheet)
        guard let self else { return }
        take(self, sheet, straight)
      }
    }
  }

  // MARK: What is said

  /// What is under black that reaches over a crop, if nobody has read it yet. The straight page only has what was left, so
  /// this is the last time that anybody can. Nil if there is nothing to read.
  private func readWhatWasCroppedOff(_ page: Page) async throws -> Hidden? {
    let blind = page.blindOverCrop
    guard !blind.isEmpty else { return nil }
    return try await engines.pages.hidden(in: packet, leaving: [], under: blind)
  }

  /// Never that a page is straight when it only couldn't be done. The others that are crooked can be laid straight all the
  /// same.
  private func sayNotStraightened(
    _ numbers: [Int], _ failed: [(page: Page.ID, why: any Error)], beside done: [Page.ID]
  ) async {
    let words = Words.current.pages
    let why = failed[0].why.localizedDescription
    let detail = done.isEmpty ? why : why + " " + words.straightened(done.count)
    let knowsAll = await knowsEveryLean()
    guard !Task.isCancelled else { return }
    let left = packet.pages.count { page in isCrooked(page) && !failed.contains { $0.page == page.id } }
    guard left > 0 else { return say(words.notStraightened(numbers), detail, kind: .problem, id: Self.straightened) }
    say(
      words.notStraightened(numbers), detail + " " + (knowsAll ? words.moreCrooked(left) : words.othersCrooked),
      kind: .problem, id: Self.straightened, button: words.straightenThem
    ) { [weak self] in self?.straightenAll() }
  }

  /// Nobody has seen most of these pages, so it is said how many were done. A cover or a photo has too few lines to tell how
  /// it lies, and nearly every scan has one. Nobody asked for it, so that is no problem, and comes after what was done.
  private func sayAllStraightened(_ done: [Page.ID], unclear: [Int], isOther: Bool) {
    let words = Words.current.pages
    let detail = unclear.isEmpty ? nil : words.tooFewLines(unclear)
    if !done.isEmpty { return say(words.straightened(done.count), detail, id: Self.straightened) }
    guard !isOther else { return }
    if detail != nil { return say(words.noOtherCrooked, detail, id: Self.straightened) }
    // One that somebody wants to have as it is goes on being crooked.
    guard !packet.pages.contains(where: leansSeen.isLeft) else { return }
    say(words.nothingElseCrooked, id: Self.straightened)
  }

  /// That a page is straight can be seen. That others aren't can't.
  private func sayStraightened(_ done: [Page.ID]) async {
    let words = Words.current.pages
    let knowsAll = await knowsEveryLean()
    let left = packet.pages.count(where: isCrooked)
    guard !Task.isCancelled, left > 0 else { return }
    say(
      words.straightened(done.count), knowsAll ? words.moreCrooked(left) : words.othersCrooked, id: Self.straightened,
      button: words.straightenThem
    ) { [weak self] in self?.straightenAll() }
  }

  private static let straightened = "straightened"
}
