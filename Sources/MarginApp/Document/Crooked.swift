import CoreGraphics
import Foundation
import MarginCore
import MarginUI

// Scans that lie crooked, and laying them straight.

extension DocumentModel {
  /// The words of a page are known now, and with them how far it leans.
  func noteLean(of id: Page.ID) {
    guard engines.pages.canStraighten, let page = page(id) else { return }
    let lean = engines.pages.lean(of: page) ?? 0
    let look = abs(lean) >= Straightening.least ? page.look : nil
    guard crooked[id] != look else { return }
    crooked[id] = look
    desk?.handChanged()
  }

  /// Said once beside the top of a page that leans, and not again once it was waved away.
  func crookedFacts(on page: Page) -> [NoteFact] {
    guard isCrooked(page) else { return [] }
    let words = Words.current.pages
    return [
      NoteFact(
        target: .crooked(page.id), title: words.liesCrooked, beside: .area(Self.top(of: page), page: page.id),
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
    crooked[id] = nil
    desk?.handChanged()
  }

  /// Lays pages straight, all of them as one step for undo. One after another, because each is a large picture.
  public func straighten(_ ids: [Page.ID]) {
    endTyping()
    straightening?.cancel()
    let words = Words.current.pages
    let gesture = Packet.Gesture()
    straightening = Task { [engines, weak self] in
      var done: [Page.ID] = []
      var failed: [(page: Page.ID, why: any Error)] = []
      var isOther = false
      for (number, id) in ids.enumerated() {
        guard let page = self?.page(id) else { continue }
        if ids.count > 2 {
          let title = words.straightening(number + 1, ids.count)
          if self?.resay(Self.straightened, title, nil, button: nil) == false {
            self?.say(title, kind: .lasting, id: Self.straightened)
          }
        }
        do {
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
          if let problem { failed.append((id, problem)) } else { done.append(id) }
        } catch is CancellationError { return } catch { failed.append((id, error)) }
      }
      guard let self else { return }
      unsay(Self.straightened)
      if !failed.isEmpty {
        sayNotStraightened(failed, beside: done)
      } else if !done.isEmpty || !isOther {
        sayStraightened(done, of: ids)
      }
    }
  }

  /// What is under black that reaches over a crop, if nobody has read it yet. The straight page only has what was left, so
  /// this is the last time that anybody can. Nil if there is nothing to read.
  private func readWhatWasCroppedOff(_ page: Page) async throws -> Hidden? {
    let blind = page.blindOverCrop
    guard !blind.isEmpty else { return nil }
    return try await engines.pages.hidden(in: packet, leaving: [], under: blind)
  }

  /// Never that a page is straight when it only couldn't be done.
  private func sayNotStraightened(_ failed: [(page: Page.ID, why: any Error)], beside done: [Page.ID]) {
    let words = Words.current.pages
    let numbers = failed.compactMap { packet.index(of: $0.page) }.map { $0 + 1 }
    // One that was taken out meanwhile is of no interest any more.
    guard !numbers.isEmpty else { return done.isEmpty ? () : sayStraightened(done, of: done) }
    // For several it is nearly always the same, and one is enough to know what to do.
    let why = failed[0].why.localizedDescription
    say(
      words.notStraightened(numbers), done.isEmpty ? why : why + " " + words.straightened(done.count), kind: .problem,
      id: Self.straightened)
  }

  /// That a page is straight can be seen. That it was straight before, or that others aren't, can't.
  private func sayStraightened(_ done: [Page.ID], of ids: [Page.ID]) {
    let words = Words.current.pages
    guard !done.isEmpty else { return say(words.isStraight(ids.count), id: Self.straightened) }
    let left = packet.pages.filter(isCrooked).map(\.id)
    guard !left.isEmpty else { return }
    say(
      words.straightened(done.count), words.moreCrooked(left.count), id: Self.straightened, button: words.straightenThem
    ) { [weak self] in self?.straighten(left) }
  }

  private static let straightened = "straightened"
}
