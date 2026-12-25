import CoreGraphics
import Foundation

/// Today's date, written the way a blank on a page asks for it.
package enum TodaysDate {
  /// The day it is. A tool that draws the app sets another one before anything else, so that its pictures stay the same.
  package nonisolated(unsafe) static var day: @Sendable () -> Date = { .now }

  /// The ways it could be written there, from the one that reads best to the shortest. None if the blank has another
  /// number of squares than a date has.
  static func ways(
    toFill blank: FormBlank, on day: Date = day(), locale: Locale = .current, calendar: Calendar = .current
  ) -> [String] {
    let asked = blank.date?.order
    let paper = blank.date?.language.map { Locale(identifier: $0) }
    let locale = paper ?? locale
    let parts = calendar.dateComponents([.year, .month, .day], from: day)
    guard let year = parts.year, let month = parts.month, let date = parts.day else { return [] }
    func numbers(_ order: DateAsked.Order, yearLength: Int, between mark: String) -> String {
      let long = String(format: "%04d", year)
      let pieces = [String(format: "%02d", date), String(format: "%02d", month), String(long.suffix(yearLength))]
      return order.places.map { pieces[$0] }.joined(separator: mark)
    }

    switch blank.kind {
    case .comb:
      guard blank.cells.count == 8 || blank.cells.count == 6 else { return [] }
      return [numbers(asked ?? .usual(in: locale), yearLength: blank.cells.count - 4, between: "")]
    case .line where blank.cells.count == 3:
      // Printed as `__/__/____`. The widest place is the year.
      let widths = blank.cells.map { max($0.width, $0.height) }
      let isShort = (widths.max() ?? 0) < (widths.min() ?? 0) * 1.3
      let usual = DateAsked.Order.usual(in: locale)
      // Where the year comes first and has no room there, Canadians go on with the month and Swedes with the day.
      let withYearLast = usual == .yearFirst ? (paper == nil ? .monthFirst : .dayFirst) : usual
      let order = asked ?? (widths[0] > widths[2] * 1.3 ? .yearFirst : withYearLast)
      return [numbers(order, yearLength: isShort ? 2 : 4, between: "/")]
    case .line, .block:
      if let asked {
        // In its usual order it is also written with the usual marks.
        let own = paper.flatMap { asked == .usual(in: $0) ? DateAsked.Order.mark(in: $0) : nil }
        return [numbers(asked, yearLength: 4, between: asked == .yearFirst ? "-" : own ?? "/")]
      }
      return [spoken(day, locale: locale, calendar: calendar)]
        + [.abbreviated, .numeric].map { length in
          day.formatted(
            Date.FormatStyle(
              date: length, time: .omitted, locale: locale, calendar: calendar, timeZone: calendar.timeZone))
        }
    case .tick, .signature: return []
    }
  }

  /// With the name of the month, so that nobody takes the day for the month.
  static func spoken(_ day: Date = day(), locale: Locale = .current, calendar: Calendar = .current) -> String {
    day.formatted(
      Date.FormatStyle(date: .long, time: .omitted, locale: locale, calendar: calendar, timeZone: calendar.timeZone))
  }
}

/// What a page says about the date it wants.
public struct DateAsked: Equatable, Sendable, Codable {
  public enum Order: String, Equatable, Sendable, Codable {
    case dayFirst, monthFirst, yearFirst

    /// Which of day, month and year comes first, second and third.
    fileprivate var places: [Int] {
      switch self {
      case .dayFirst: [0, 1, 2]
      case .monthFirst: [1, 0, 2]
      case .yearFirst: [2, 1, 0]
      }
    }

    static func usual(in locale: Locale) -> Order {
      let format = DateFormatter.dateFormat(fromTemplate: "yMd", options: 0, locale: locale) ?? "M/d/y"
      let order = format.filter { "yMd".contains($0) }
      return order.hasPrefix("y") ? .yearFirst : order.hasPrefix("d") ? .dayFirst : .monthFirst
    }

    /// What stands between the numbers of a date there: *24.12.2026* in German.
    fileprivate static func mark(in locale: Locale) -> String {
      let format = DateFormatter.dateFormat(fromTemplate: "yMd", options: 0, locale: locale) ?? ""
      return format.first { ".-/".contains($0) }.map(String.init) ?? "/"
    }

    /// From what is printed at a blank, such as `MM/DD/YYYY`, `TT.MM.JJJJ` or `(day, month, year)`.
    init?(printed text: String) {
      let letters = text.lowercased().filter(\.isLetter)
      func has(_ guides: [String]) -> Bool { guides.contains(where: letters.contains) }
      if has(["mmddyy", "monthdayyear", "modayyear"]) {
        self = .monthFirst
      } else if has(["yyyymmdd", "jjjjmmtt", "aaaammjj", "aaaammdd", "yearmonthday", "jahrmonattag"]) {
        self = .yearFirst
      } else if has([
        "ddmmyy", "ttmmjj", "jjmmaa", "ddmmaa", "ddmmjj", "ggmmaa", "daymonthyear", "tagmonatjahr", "jourmoisannée",
        "díamesaño", "giornomeseanno",
      ]) {
        self = .dayFirst
      } else {
        return nil
      }
    }
  }

  /// Nil if the page doesn't say.
  public var order: Order?
  /// Whether it says no more than *Date*, as beside a signature. Then today is most likely meant.
  public var isPlain: Bool
  /// How dates are written in the language of the page, as `PaperLanguage` says it. Nil for the way of this Mac.
  public var language: String?

  public init(order: Order? = nil, isPlain: Bool = true) {
    self.order = order
    self.isPlain = isPlain
  }

  init(label: String, printed: String) {
    order = Order(printed: printed) ?? Order(printed: label)
    let words = label.lowercased().split { !$0.isLetter }.map(String.init)
    isPlain = words.allSatisfy(Self.plain.contains)
  }

  private static let plain: Set = [
    "date", "dated", "datum", "data", "fecha", "dato", "dag", "today", "todays", "s", "signed", "signature", "signing",
    "of", "on", "the", "this", "heute", "day", "month", "year", "mm", "dd", "yyyy", "yy", "tt", "jj", "jjjj", "aaaa",
    "jour", "mois", "année",
  ]
}
