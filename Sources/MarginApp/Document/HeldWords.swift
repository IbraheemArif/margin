import CoreGraphics
import Foundation
import MarginCore
import MarginUI

// The words that were blacked out: what the margin calls them, and where else they are written.

extension DocumentModel {
  /// What some covered words are: *Passport*, *Date of birth*. Nil if nobody knows what they say.
  func name(of blackout: Blackout, on id: Page.ID) -> String? {
    page(id).flatMap { name(of: blackout, over: $0.words(under: blackout), on: $0) }
  }

  /// - Parameter words: What it covers.
  func name(of blackout: Blackout, over words: [String], on page: Page) -> String? {
    guard let text = Self.shown(words) else { return nil }
    // What was found as something else is no date, and there can be thousands of them.
    if blackout.kind == nil || blackout.kind == .date, isBirthday(text, blackout, on: page) {
      return Words.current.details.birthDate
    }
    var name: String {
      // Digits that were typed into boxes, a few in each, are one number.
      let isNumber = words.count > 1 && words.allSatisfy { $0.allSatisfy(\.isNumber) }
      return heldName(of: isNumber ? words.joined() : text)
    }
    // What is printed before a number, such as *Passport*, says more than that it is one.
    guard let kind = blackout.kind, kind != .number || !text.hasPrefix(name) else { return name }
    return Words.current.hiding.kind(kind)
  }

  /// What a black area covers, printed or typed, for showing it in the margin.
  func text(under blackout: Blackout, on id: Page.ID) -> String? {
    page(id).flatMap { Self.shown($0.words(under: blackout)) }
  }

  static func shown(_ words: [String]) -> String? {
    words.isEmpty ? nil : words.joined(separator: " ").withoutLoosePunctuation
  }

  /// Pages that stay here. Nobody who blacked something out on one meant it to be read on the others.
  var heldPages: [Page] { packet.heldPages }

  /// A date, if the words with it say *born* or *birth*. Nobody reads a page only for this: it is asked again as soon as
  /// a page near the window was read, and until then it is what it was before.
  private func isBirthday(_ text: String, _ blackout: Blackout, on page: Page) -> Bool {
    guard text.contains(where: \.isNumber) else { return false }
    if !Self.saysBirth(text) {
      guard texts.text(on: page) != nil else {
        return known[page.id]?.held?.facts.contains {
          $0.beside == .area(blackout.area, page: page.id) && $0.detail == text
            && $0.title == Words.current.details.birthDate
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

extension FoundPlace {
  /// Whether another place is a part of this one.
  func holds(_ other: FoundPlace) -> Bool {
    page == other.page
      && other.areas.allSatisfy { area in
        areas.contains { $0.insetBy(dx: -1, dy: -1).contains(area) }
      }
  }
}
