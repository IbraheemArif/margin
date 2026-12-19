import CoreGraphics
import Foundation
import MarginCore
import MarginUI
import SwiftUI

/// What a note in the margin is about.
public enum NoteTarget: Hashable, Sendable {
  case blank(BlankPlace)
  case held(HeldItem.ID)

  var id: String {
    switch self {
    case .blank(let place): "\(place.page) \(place.blank)"
    case .held(let id): id.uuidString
    }
  }
}

/// One note before it has a place in the margin.
struct NoteFact: Equatable {
  var target: NoteTarget
  var title: String
  var detail: String?
  var suggestion: String?
  /// What it stands beside: a place on a page, or the gap before a page that is sent.
  enum Beside: Equatable {
    case area(CGRect, page: Page.ID)
    case gap(Int)
  }
  var beside: Beside
  var isCounted = true
  var isPage = false
}

extension DocumentModel {
  /// Everything that waits for the person, and everything held back.
  var noteFacts: [NoteFact] {
    waitingFacts + heldFacts
  }

  /// How many things still need the person.
  public var waitingCount: Int { waitingFacts.count(where: \.isCounted) }
  func waitingCount(on pages: Set<Page.ID>) -> Int {
    waitingFacts.count { fact in
      guard fact.isCounted, case .area(_, let page) = fact.beside else { return false }
      return pages.contains(page)
    }
  }
  public var heldDetailCount: Int { packet.pages.reduce(0) { $0 + $1.blackoutCount } }
  public var heldPageCount: Int { packet.heldBack.count - heldDetailCount }

  private var waitingFacts: [NoteFact] {
    packet.pages.flatMap { page -> [NoteFact] in
      let all = blanks(on: page.id)
      var asked: Set<String> = []
      return all.compactMap { blank in
        let place = BlankPlace(page: page.id, blank: blank.id)
        guard let choice = blank.choice else {
          let isActive = activeBlank == place
          guard isActive || (isEmpty(blank, at: place) && !blank.isOptional) else { return nil }
          return NoteFact(
            target: .blank(place), title: blank.name, suggestion: suggestion(for: blank, at: place),
            beside: .area(blank.area, page: page.id), isCounted: !blank.isOptional)
        }
        // One question, however many boxes it has.
        guard asked.insert(choice.id).inserted else { return nil }
        let active = all.first {
          $0.choice?.id == choice.id && activeBlank == BlankPlace(page: page.id, blank: $0.id)
        }
        guard active != nil || (!blank.isOptional && !isAnswered(choice, on: page.id)) else {
          return nil
        }
        return NoteFact(
          target: .blank(BlankPlace(page: page.id, blank: (active ?? blank).id)),
          title: choice.name, beside: .area((active ?? blank).area, page: page.id),
          isCounted: !blank.isOptional)
      }
    }
  }

  private var heldFacts: [NoteFact] {
    var pagesBefore = 0
    return packet.heldBack.map { item in
      switch item.kind {
      case .area(let blackout, let page):
        return NoteFact(
          target: .held(item.id),
          title: name(of: blackout, on: page) ?? "Part of the page",
          detail: blackout.text?.withoutLoosePunctuation, beside: .area(blackout.area, page: page))
      case .page(let page, let gap):
        pagesBefore += 1
        return NoteFact(
          target: .held(item.id), title: Words.current.pages.page(gap + pagesBefore),
          detail: pageTitles[page.id].flatMap { $0.isEmpty ? nil : $0 }, beside: .gap(gap),
          isPage: true)
      }
    }
  }

  /// What some words under a black area are. It is worked out once for each, because that takes a
  /// third of a millisecond, and the margin is asked again with every change.
  func heldName(of text: String) -> String {
    if let name = heldNames[text] { return name }
    let name = engines.pages.name(for: text)
    heldNames[text] = name
    return name
  }

  /// The line of serif over the margin, and the soft one under it.
  public var head: MarginHead {
    let words = Words.current.margin
    let count = waitingCount
    let held = words.held(heldDetailCount, heldPageCount)
    // Only a form that is filled in is ready. Of a letter nobody knows that.
    guard packet.pages.contains(where: { blanks(on: $0.id).contains { !$0.isOptional } }) else {
      let page = currentPage.flatMap { packet.index(of: $0) } ?? 0
      return MarginHead(
        title: words.position(page + 1, packet.pages.count), detail: held ?? "")
    }
    return MarginHead(
      title: words.leftToFill(count),
      detail: held ?? (count == 0 ? words.ready : count > 1 ? words.nextHint : words.oneHint))
  }

  // MARK: What the notes do

  /// Goes to what a note is about.
  public func go(to target: NoteTarget) {
    switch target {
    case .blank(let place): goToBlank(place)
    case .held(let id):
      guard let page = packet.page(with: id), let mark = page[id] else {
        goToGap(of: id)
        return
      }
      // These tools begin something anywhere, also right beside the area, where its dots would be.
      select(tool == .draw || tool == .blackOut ? nil : id)
      desk?.takeKeyboard()
      desk?.reveal(page.id, mark.frame, isGentle: true)
    }
  }

  /// The black area that the pointer is on the note of.
  var pointedArea: (page: Page, mark: Mark)? {
    guard case .held(let id) = pointedNote, let page = packet.page(with: id), let mark = page[id]
    else { return nil }
    return (page, mark)
  }

  private func goToGap(of id: HeldItem.ID) {
    for item in packet.heldBack where item.id == id {
      guard case .page(_, let gap) = item.kind else { return }
      let page = packet.pages[min(gap, packet.pages.count - 1)]
      // The gap is above the page that follows it, or at the foot of the last one.
      let edge = gap < packet.pages.count ? page.size.height : 0
      desk?.reveal(
        page.id, CGRect(x: 0, y: edge - 1, width: page.size.width, height: 2), isGentle: true)
    }
  }

  /// Reads what stands first on a page that is held back, so that its note can say which one it is.
  func readTitles() {
    for item in packet.heldBack {
      guard case .page(let page, _) = item.kind, pageTitles[page.id] == nil else { continue }
      pageTitles[page.id] = ""
      Task { [engines, weak self] in
        let words = (try? await engines.pages.words(on: page)) ?? []
        let line = words.filter { $0.line == words.first?.line }.map(\.text)
        self?.pageTitles[page.id] = line.joined(separator: " ")
        self?.desk?.handChanged()
      }
    }
  }
}
