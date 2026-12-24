import CoreGraphics
import Foundation
import MarginCore
import MarginUI

// The words that were blacked out: what the margin calls them, and where else they are written.

extension DocumentModel {
  /// What some covered words are: *Passport*, *Date of birth*. Nil if nobody knows what they say.
  func name(of blackout: Blackout, _ mark: Mark.ID, on page: Page) -> String? {
    guard let text = blackout.text?.withoutLoosePunctuation else { return nil }
    // What was found as something else is no date, and there can be thousands of them.
    if blackout.kind == nil || blackout.kind == .date, isBirthday(text, blackout, mark, on: page) {
      return Words.current.details.birthDate
    }
    // What is printed before a number, such as *Passport*, says more than that it is one.
    guard let kind = blackout.kind, kind != .number || !text.hasPrefix(heldName(of: text)) else {
      return heldName(of: text)
    }
    return Words.current.hiding.kind(kind)
  }

  /// Pages that stay here. Nobody who blacked something out on one meant it to be read on the others.
  var heldPages: [Page] { packet.heldPages }

  /// Everything that is blacked out in the document, on the pages that go and on those that don't.
  var wordsToHide: [String] { (packet.pages + heldPages).flatMap(\.coveredWords) }

  /// A date, if the words with it say *born* or *birth*. Nobody reads a page only for this: it is asked again as soon as
  /// a page near the window was read, and until then it is what it was before.
  private func isBirthday(_ text: String, _ blackout: Blackout, _ mark: Mark.ID, on page: Page) -> Bool {
    guard text.contains(where: \.isNumber) else { return false }
    if !Self.saysBirth(text) {
      guard texts.text(on: page) != nil else {
        return known[page.id]?.held?.facts.contains {
          $0.target == .held(mark) && $0.title == Words.current.details.birthDate && $0.detail == text
            && $0.beside == .area(blackout.area, page: page.id)
        } ?? false
      }
      guard texts.words(on: page).beside(blackout.area).contains(where: { Self.saysBirth($0.text) }) else {
        return false
      }
    }
    return Self.dates?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
  }

  private static let dates = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)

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
    let loose = Self.loose
    var text = self
    // Nearly always there is none, and thousands of black areas are asked for it at once.
    if unicodeScalars.first.map(loose.contains) == true || unicodeScalars.last.map(loose.contains) == true {
      text = trimmingCharacters(in: loose)
    }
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

extension String {
  private static let loose = CharacterSet(charactersIn: ",.;:!?…\"'“”‘’«»").union(.whitespacesAndNewlines)
}

extension PageReading {
  /// What the last look has to know about words that are blacked out: wherever the pages that are
  /// sent say them.
  ///
  /// - Parameter covered: What else is meant to be hidden, such as on pages of the document that aren't among these.
  func placesOfHeldWords(on pages: [Page], covered: [String] = []) async -> [MarginCore.LastLook.Place] {
    let held = MarginCore.LastLook.heldWords(in: pages.flatMap(\.coveredWords) + covered)
    guard !held.isEmpty else { return [] }
    var places: [MarginCore.LastLook.Place] = []
    for page in pages {
      let words = (try? await words(on: page)) ?? []
      for words in [words.map { FoundWord($0.text, in: $0.area) }] + page.typedWords {
        places += MarginCore.LastLook.places(of: held, on: page.id, among: words)
      }
    }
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
