import DeskKit
import Foundation
import MarginCore
import Testing

@testable import MarginApp

@Suite struct TodaysDateTests {
  private let day = Date(timeIntervalSince1970: 1_809_604_800)  // 6 May 2027, noon in London
  private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
    return calendar
  }
  private let canada = Locale(identifier: "en_CA")
  private let america = Locale(identifier: "en_US")
  private let germany = Locale(identifier: "de_DE")

  private func blank(_ kind: FormBlank.Kind, _ label: String, printed: String = "", cells: [CGFloat] = []) -> FormBlank
  {
    var blank = FormBlank(
      id: "date", kind: kind, area: CGRect(x: 100, y: 100, width: 200, height: 20),
      cells: cells.enumerated().map { CGRect(x: 100 + CGFloat($0.offset) * 50, y: 100, width: $0.element, height: 18) },
      name: label)
    blank.date = DateAsked(label: label, printed: printed)
    return blank
  }

  private func ways(_ blank: FormBlank, _ locale: Locale) -> [String] {
    TodaysDate.ways(toFill: blank, on: day, locale: locale, calendar: calendar)
  }

  @Test("On a plain line the month has its name, and a page that says how it wants a date gets it so")
  func lines() {
    #expect(ways(blank(.line, "Date"), america).first == "May 6, 2027")
    #expect(ways(blank(.line, "Datum"), germany).first == "6. Mai 2027")
    #expect(ways(blank(.line, "Date (MM/DD/YYYY)"), germany) == ["05/06/2027"])
    #expect(ways(blank(.line, "Datum", printed: "TT.MM.JJJJ"), america) == ["06/05/2027"])
    #expect(ways(blank(.line, "Date", printed: "YYYY-MM-DD"), america) == ["2027-05-06"])
  }

  @Test("Squares get the digits alone, in the order the page or the country has")
  func squares() {
    let eight = [CGFloat](repeating: 12, count: 8)
    #expect(ways(blank(.comb, "Date", cells: eight), america) == ["05062027"])
    #expect(ways(blank(.comb, "Date (day, month, year)", cells: eight), america) == ["06052027"])
    #expect(ways(blank(.comb, "Date", printed: "D D M M Y Y", cells: Array(eight.prefix(6))), america) == ["060527"])
    #expect(ways(blank(.comb, "Date", cells: Array(eight.prefix(5))), america).isEmpty)
  }

  @Test("A line in three parts gets a part in each, and the printed strokes are not written again")
  func parts() throws {
    let blank = blank(.line, "Date", cells: [22, 22, 44])
    let value = try #require(ways(blank, canada).first)
    #expect(value == "05/06/2027")
    let page = Packet(try SourceFile(contents: Papers.form(), from: URL(filePath: "/nowhere/Form.pdf"))).pages[0]
    let placed = AnswerSetting.placement(of: value, in: blank, on: page)
    guard case .letters(let runs, _, _) = placed.place else { return #expect(Bool(false), "nothing was placed") }
    #expect(runs.map(\.text) == ["05", "06", "2027"] && placed.remainder.isEmpty)
    #expect(placed.carets.count == value.utf16.count + 1)
    for (run, cell) in zip(runs, blank.cells) { #expect(cell.insetBy(dx: -2, dy: -2).contains(run.origin)) }
    for text in ["", "0", "05/", "05//06", "é/🙂", "05/06/2027/1", "123456789"] {
      #expect(AnswerSetting.placement(of: text, in: blank, on: page).carets.count == text.utf16.count + 1, "\(text)")
    }
  }

  @Test("Only a date that says nothing else is taken for today's without being asked")
  func plain() {
    for label in ["Date", "Date:", "Today’s date", "Date signed", "Datum", "Date (MM/DD/YYYY)"] {
      #expect(DateAsked(label: label, printed: "").isPlain, "\(label)")
    }
    for label in ["Date of accident", "Moving date", "Expiry date", "Einzugsdatum"] {
      #expect(!DateAsked(label: label, printed: "").isPlain, "\(label)")
    }
  }
}
