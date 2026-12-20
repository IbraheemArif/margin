import Foundation
import MarginCore
import MarginUI
import NaturalLanguage

/// Finds everything of one kind that people often have to hold back. All of it is done on this Mac.
enum PrivateKinds {
  static func places(of kind: PrivateKind, in pages: [Page], with reader: any PageReading) async throws -> [FoundPlace]
  {
    var found: [FoundPlace] = []
    for page in pages {
      try Task.checkCancellation()
      let words = (try? await reader.words(on: page)) ?? []
      try Task.checkCancellation()
      found += words.places(on: page.id) { ranges(of: kind, in: $0) }
    }
    return found
  }

  static func ranges(of kind: PrivateKind, in text: String) -> [NSRange] {
    switch kind {
    case .phone: return phones(in: text)
    case .email: return matches(#"[A-Z0-9._%+\-]+@[A-Z0-9.\-]+\.[A-Z]{2,}"#, in: text)
    case .number:
      // Accounts, cards and identity numbers: long, however they are parted, or with letters like an IBAN.
      let iban = matches(#"\b[A-Z]{2}\d{2}(?: ?[A-Z0-9]{4}){3,7}(?: ?[A-Z0-9]{1,3})?\b"#, in: text)
      let long = matches(#"(?<![\d.,])\d(?:[ \-–]?\d){7,}(?![\d.,]*\d)"#, in: text)
      let social = matches(#"\b\d{3}-\d{2}-\d{4}\b"#, in: text)
      let dates = Set(detected(.date, in: text))
      let others = iban + phones(in: text)
      let all = iban + long.filter { range in !others.contains { NSIntersectionRange($0, range).length > 0 } }
      return all
        + social.filter { range in !all.contains { NSIntersectionRange($0, range).length > 0 } && !dates.contains(range)
        }
    case .date: return detected(.date, in: text).filter { digits($0, in: text) > 0 }.map { withoutLead($0, in: text) }
    case .amount:
      return matches(
        #"(?:[$€£¥]|USD|CAD|EUR|GBP)\s?\d[\d.,]*\d|[$€£¥]\s?\d|\d[\d.,]*\s?(?:€|USD|CAD|EUR|GBP|dollars|euros)\b"#,
        in: text)
    case .name: return names(in: text)
    }
  }

  /// The Mac knows those of every country, and not those that are made up or written in a way of their own.
  private static func phones(in text: String) -> [NSRange] {
    let known = detected(.phoneNumber, in: text).filter { (7...15).contains(digits($0, in: text)) }
    let usual = matches(
      #"(?<![\d\-])(?:\+\d{1,3}[ .\-]?)?(?:\(\d{2,4}\) ?|\d{3}[ .\-])\d{3}[ .\-]\d{4}(?![\d\-])"#, in: text)
    let all = known + usual.filter { range in !known.contains { NSIntersectionRange($0, range).length > 0 } }
    // Cards, accounts and identity numbers have parts that the Mac takes for a phone number.
    let cards = matches(
      #"\d{4}[ \-]\d{4}[ \-]\d{4}|\b\d{3}-\d{2}-\d{4}\b|\b[A-Z]{2}\d{2} [A-Z0-9]{4} (?:\d{4} ?)+\d*"#, in: text)
    return all.filter { range in !cards.contains { NSIntersectionRange($0, range).length > 0 } }
  }

  /// *Before 14 March* is a date to the Mac, and only the date itself is meant.
  private static func withoutLead(_ range: NSRange, in text: String) -> NSRange {
    let words = (text as NSString).substring(with: range)
    let lead = words.prefix { !$0.isNumber && !$0.isUppercase }
    return NSRange(location: range.location + lead.utf16.count, length: range.length - lead.utf16.count)
  }

  private static func digits(_ range: NSRange, in text: String) -> Int {
    (text as NSString).substring(with: range).count(where: \.isNumber)
  }

  private static func detected(_ type: NSTextCheckingResult.CheckingType, in text: String) -> [NSRange] {
    let detector = try? NSDataDetector(types: type.rawValue)
    return detector?.matches(in: text, range: NSRange(text.startIndex..., in: text)).map(\.range) ?? []
  }

  private static func matches(_ pattern: String, in text: String) -> [NSRange] {
    let finder = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive)
    return finder?.matches(in: text, range: NSRange(text.startIndex..., in: text)).map(\.range) ?? []
  }

  private static func names(in text: String) -> [NSRange] {
    let tagger = NLTagger(tagSchemes: [.nameType])
    tagger.string = text
    var found: [NSRange] = []
    tagger.enumerateTags(
      in: text.startIndex..<text.endIndex, unit: .word, scheme: .nameType,
      options: [.omitWhitespace, .omitPunctuation, .joinNames]
    ) { tag, range in
      if tag == .personalName { found.append(NSRange(range, in: text)) }
      return true
    }
    return found
  }
}

extension DocumentModel {
  /// Blacks out everything of one kind in the whole document, as one step. Each has its note in the margin then, where
  /// it can be put back.
  func blackOutAll(_ kind: PrivateKind) {
    endTyping()
    select(nil)
    hidingKind?.cancel()
    let pages = packet.pages
    let words = Words.current.tray
    let id = "kind"
    hidingKind = Task { [engines, weak self] in
      let slow = Task { [weak self] in
        try await Task.sleep(for: .seconds(0.6))
        self?.say(words.lookingForKind, kind: .problem, id: id)
      }
      let found = (try? await PrivateKinds.places(of: kind, in: pages, with: engines.pages)) ?? []
      slow.cancel()
      guard !Task.isCancelled, let self, await self.sheetIsClosed() else { return }
      self.unsay(id)
      let open = found.filter { place in
        guard let page = self.page(place.page), pages.contains(where: { $0.id == page.id && $0.look == page.look })
        else {
          return false
        }
        return !place.isHidden(under: page.blackAreas)
      }
      guard !open.isEmpty else {
        return self.say(words.noneOfKind(kind), words.lookYourself, id: id)
      }
      let gesture = Packet.Gesture()
      let isDone = self.change { packet in
        for place in open {
          for area in place.areas {
            try packet.add(.blackout(area, text: place.text), to: place.page, during: gesture)
          }
        }
      }
      guard isDone else { return }
      self.desk?.handChanged()
      self.say(words.hidKind(kind, open.count), words.lookYourself, id: id, button: Words.current.pages.undo) {
        [weak self] in
        self?.undo()
      }
    }
  }
}
