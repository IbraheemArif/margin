import Foundation
import MarginCore

/// A date with its day, month and year, in the orders in which people write it. Somebody who covered *9 June 1994* means
/// *June 9, 1994* and *09/06/1994* as well.
struct SaidDate: Equatable {
  let day: Int
  let month: Int
  let year: Int

  /// All dates among the pieces of a text, with where they stand.
  static func places(in pieces: [String]) -> [(range: Range<Int>, word: Hidden.Word)] {
    var places: [(range: Range<Int>, word: Hidden.Word)] = []
    var start = 0
    while start < pieces.count {
      let count = [1, 3].first { start + $0 <= pieces.count && !read(Array(pieces[start..<start + $0])).isEmpty }
      guard let count else {
        start += 1
        continue
      }
      let said = Array(pieces[start..<start + count])
      let text = said.joined(separator: " ")
      places.append((start..<start + count, Hidden.Word(text, ways: [text] + Set(read(said).flatMap(\.ways)).sorted())))
      start += count
    }
    return places
  }

  /// What some pieces say. *09/06/1994* is the ninth of June or the sixth of September, and nobody can tell.
  private static func read(_ pieces: [String]) -> [SaidDate] {
    var parts = pieces
    if pieces.count == 1 {
      parts = pieces[0].split(whereSeparator: { "/.-".contains($0) }).map(String.init)
      guard parts.count == 3, parts.allSatisfy({ $0.allSatisfy(\.isNumber) || months[$0.lowercased()] != nil }) else {
        return []
      }
    }
    guard parts.count == 3 else { return [] }
    if parts[0].count == 4, Int(parts[0]) != nil { parts.reverse() }
    guard let year = Int(parts[2]), parts[2].count == 4, (1_800...2_200).contains(year) else { return [] }
    func day(_ text: String) -> Int? {
      text.wholeMatch(of: /(\d{1,2})(st|nd|rd|th|er)?/).flatMap { Int($0.1) }.flatMap {
        (1...31).contains($0) ? $0 : nil
      }
    }
    func month(_ text: String) -> Int? { months[text.lowercased()] }
    if let day = day(parts[0]), let month = month(parts[1]) { return [SaidDate(day: day, month: month, year: year)] }
    if let month = month(parts[0]), let day = day(parts[1]) { return [SaidDate(day: day, month: month, year: year)] }
    guard pieces.count == 1, let first = day(parts[0]), let second = day(parts[1]) else { return [] }
    return [(first, second), (second, first)].filter { $0.1 <= 12 }.map { SaidDate(day: $0.0, month: $0.1, year: year) }
  }

  private var ways: [String] {
    let (long, short) = (Self.names[month - 1], Self.names[month - 1].prefix(3))
    let numbers = [String(format: "%02d", day), String(format: "%02d", month)]
    return [
      "\(day) \(long) \(year)", "\(long) \(day) \(year)", "\(day) \(short) \(year)", "\(short) \(day) \(year)",
      "\(numbers[0])/\(numbers[1])/\(year)", "\(numbers[1])/\(numbers[0])/\(year)", "\(day)/\(month)/\(year)",
      "\(month)/\(day)/\(year)", "\(year)-\(numbers[1])-\(numbers[0])",
    ]
  }

  private static let names = Calendar(identifier: .gregorian).with(Locale(identifier: "en_GB")).monthSymbols

  /// In the languages that the labels know as well.
  private static let months: [String: Int] = {
    var months: [String: Int] = [:]
    for language in ["en", "de", "fr", "es", "it", "nl", "pt"] {
      let calendar = Calendar(identifier: .gregorian).with(Locale(identifier: language))
      for symbols in [calendar.monthSymbols, calendar.shortMonthSymbols] {
        for (index, name) in symbols.enumerated() {
          months[name.lowercased().trimmingCharacters(in: .punctuationCharacters)] = index + 1
        }
      }
    }
    return months
  }()
}

extension Calendar {
  fileprivate func with(_ locale: Locale) -> Calendar {
    var calendar = self
    calendar.locale = locale
    return calendar
  }
}
