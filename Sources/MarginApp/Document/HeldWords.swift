import CoreGraphics
import Foundation
import MarginCore
import MarginUI

// The words that were blacked out: what the margin calls them, and where else they are written.

extension DocumentModel {
  /// What some covered words are: *Passport*, *Date of birth*. Nil if nobody knows what they say.
  func name(of blackout: Blackout, on id: Page.ID) -> String? {
    guard let text = blackout.text?.withoutLoosePunctuation else { return nil }
    if isBirthday(text, at: blackout.area, on: id) { return Words.current.details.birthDate }
    let name = heldName(of: text)
    guard let kind = blackout.kind else { return name }
    // What is printed before a number, such as *Passport*, says more than that it is one.
    return kind == .number && text.hasPrefix(name) ? name : Words.current.hiding.kind(kind)
  }

  /// Pages that stay here. Nobody who blacked something out on one meant it to be read on the others.
  var heldPages: [Page] {
    packet.heldBack.compactMap { if case .page(let page, _) = $0.kind { page } else { nil } }
  }

  /// Everything that is blacked out in the document, on the pages that go and on those that don't.
  var wordsToHide: [String] { (packet.pages + heldPages).flatMap(\.coveredWords) }

  /// A date, if the words with it say *born* or *birth*.
  private func isBirthday(_ text: String, at area: CGRect, on id: Page.ID) -> Bool {
    guard text.contains(where: \.isNumber) else { return false }
    if !Self.saysBirth(text) {
      guard let page = page(id) else { return false }
      texts.read(page)
      guard texts.words(on: page).beside(area).contains(where: { Self.saysBirth($0.text) }) else {
        return false
      }
    }
    let finder = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)
    return finder?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
  }

  private static func saysBirth(_ text: String) -> Bool {
    let text = text.lowercased()
    return text.contains("birth")
      || text.split { !$0.isLetter }.contains("born")
  }
}

extension Blackout {
  /// What it was found as, if it was one of the private details. It is kept as the reason, by its plain name, so that
  /// the note says it in whatever language the app speaks when the document is opened again.
  var kind: PrivateKind? { reason.flatMap(PrivateKind.init) }
}

extension [PageWord] {
  /// The words that say what stands in an area: the few before it on its line, or else the ones
  /// right above it and under it.
  func beside(_ area: CGRect) -> [PageWord] {
    let line = filter { abs($0.area.midY - area.midY) < area.height * 0.5 }
    let before = line.filter { $0.area.maxX <= area.minX + 1 }.sorted {
      $0.area.minX > $1.area.minX
    }
    // Another number has words of its own.
    var near = Array(before.prefix(5).prefix { !$0.text.contains(where: \.isNumber) })
    near += filter { word in
      let gap = Swift.max(word.area.minY - area.maxY, area.minY - word.area.maxY)
      return gap > -area.height * 0.5 && gap < area.height && word.area.maxX > area.minX
        && word.area.minX < area.maxX
    }
    return near
  }
}

extension String {
  /// Without the comma or the full stop of the sentence it stood in. Only for showing it: what is
  /// covered is covered with its comma.
  var withoutLoosePunctuation: String {
    let loose = CharacterSet(charactersIn: ",.;:!?…\"'“”‘’«»").union(.whitespacesAndNewlines)
    var text = trimmingCharacters(in: loose)
    // A bracket stays with its other half, as in *(555) 0104*.
    for (open, close) in [("(", ")"), ("[", "]")] as [(Character, Character)] {
      if text.first == open,
        !text.contains(close) || text.firstIndex(of: close) == text.indices.last
      {
        text.removeFirst()
        if text.last == close { text.removeLast() }
      } else if text.last == close, !text.contains(open) {
        text.removeLast()
      }
    }
    return text.isEmpty ? self : text.trimmingCharacters(in: loose)
  }
}

/// Something is blacked out, and nobody could look on some pages whether they still say it.
struct PagesNotChecked: LocalizedError {
  /// Counted from 1.
  var pages: [Int]

  var errorDescription: String? { Words.current.look.notChecked(pages) }

  func counted(as numbers: [Int]) -> PagesNotChecked {
    PagesNotChecked(pages: pages.compactMap { numbers.indices.contains($0 - 1) ? numbers[$0 - 1] : nil })
  }
}

extension PageReading {
  /// What the last look has to know about words that are blacked out: wherever the pages that are
  /// sent say them. Throws `PagesNotChecked` if one of them couldn't be read.
  ///
  /// - Parameters:
  ///   - covered: What else is meant to be hidden, such as on pages of the document that aren't among these.
  ///   - progress: Called after each page with the part that is done.
  func placesOfHeldWords(
    on pages: [Page], covered: [String] = [], progress: @Sendable (Double) -> Void = { _ in }
  ) async throws -> [MarginCore.LastLook.Place] {
    let held = MarginCore.LastLook.Sought(
      MarginCore.LastLook.heldWords(in: pages.flatMap(\.coveredWords) + covered))
    guard !held.isEmpty else { return [] }
    var (places, unread): ([MarginCore.LastLook.Place], [Int]) = ([], [])
    try await eachPage(of: pages) { page, words in
      words.map { words in
        ([words.map { FoundWord($0.text, in: $0.area) }] + page.typedWords).flatMap {
          MarginCore.LastLook.places(of: held, on: page.id, among: $0)
        }
      }
    } take: { index, found in
      if let found { places += found } else { unread.append(index + 1) }
      progress(Double(index + 1) / Double(pages.count))
    }
    guard unread.isEmpty else { throw PagesNotChecked(pages: unread) }
    return places
  }
}

extension FoundPlace {
  /// Whether another place is a part of this one.
  func holds(_ other: FoundPlace) -> Bool {
    page == other.page
      && other.areas.allSatisfy { area in
        areas.contains { $0.insetBy(dx: -1, dy: -1).contains(area) }
      }
  }
}
