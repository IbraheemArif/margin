import Testing

@testable import MarginUI

/// Page numbers as people type them.
@Suite("Page numbers that are typed")
struct PickedNumbersTests {
  @Test(
    "What can be understood is understood",
    arguments: [
      ("1-3, 7-9", [1, 2, 3, 7, 8, 9]), ("3,1", [1, 3]), ("7-", [7, 8, 9]), ("-2", [1, 2]),
      ("all", [1, 2, 3, 4, 5, 6, 7, 8, 9]),
      ("ALL", [1, 2, 3, 4, 5, 6, 7, 8, 9]), ("", []), ("  ", []), (" 1 - 3 ,7 ", [1, 2, 3, 7]), ("1 3 5", [1, 3, 5]),
      ("1–3", [1, 2, 3]), ("1 — 3", [1, 2, 3]), ("1−3", [1, 2, 3]), ("9-7", [7, 8, 9]), ("2-2", [2]),
      ("1;3,,5,", [1, 3, 5]),
      ("3, 1-4, 3", [1, 2, 3, 4]), ("007", [7]), ("٣", [3]), ("1-3,\n7", [1, 2, 3, 7]), ("7-, 1", [1, 7, 8, 9]),
    ] as [(String, Set<Int>)])
  func understood(text: String, numbers: Set<Int>) {
    let read = PickedNumbers(text, of: 9, leftOut: [])
    #expect(read.numbers == numbers && read.problem == nil, "\(text)")
  }

  @Test(
    "Numbers that no page has are said, and the others count",
    arguments: [
      ("12", [], "12"), ("0", [], "0"), ("1, 12", [1], "12"), ("8-12", [8, 9], "12"), ("0-2", [1, 2], "0"),
      ("12-", [], "12"), ("12-14", [], "12"), ("-12", [1, 2, 3, 4, 5, 6, 7, 8, 9], "12"),
      ("99999999999999999999999", [], "99999999999999999999999"),
      ("9-99999999999999999999999", [9], "99999999999999999999999"),
    ] as [(String, Set<Int>, String)])
  func missing(text: String, numbers: Set<Int>, wrong: String) {
    let read = PickedNumbers(text, of: 9, leftOut: [])
    #expect(read.numbers == numbers && read.problem == .missing(wrong), "\(text)")
  }

  @Test(
    "Rubbish is named, and what stands beside it still counts",
    arguments: [
      ("abc", [], "abc"), ("1-3, x", [1, 2, 3], "x"), ("-", [], "-"), ("1-3-5, 7", [7], "1-3-5"), ("1--3", [], "1--3"),
      ("2.5", [], "2.5"), ("1, two, 33", [1], "two"), ("½", [], "½"), ("3a", [], "3a"),
    ] as [(String, Set<Int>, String)])
  func rubbish(text: String, numbers: Set<Int>, part: String) {
    let read = PickedNumbers(text, of: 9, leftOut: [])
    #expect(read.numbers == numbers && read.problem == .unreadable(part), "\(text)")
  }

  @Test("Numbers are written as short as they go, and read back as the same")
  func written() {
    #expect(PickedNumbers.text(of: [9, 1, 3, 7, 8]) == "1, 3, 7-9")
    #expect(PickedNumbers.text(of: [1, 2], dash: "–") == "1–2" && PickedNumbers.text(of: [Int]()).isEmpty)
    for bits in 0..<512 {
      let numbers = Set((1...9).filter { bits & (1 << ($0 - 1)) != 0 })
      let read = PickedNumbers(PickedNumbers.text(of: numbers), of: 9, leftOut: [])
      #expect(read.numbers == numbers && read.problem == nil)
    }
  }

  @Test("A page that was left out is only meant by its own number, and what is written says so")
  func leftOut() {
    let cases: [(String, Set<Int>)] = [
      ("all", [1, 3, 4, 5, 7, 8, 9]), ("1-9", [1, 3, 4, 5, 7, 8, 9]), ("-3", [1, 3]), ("5-", [5, 7, 8, 9]),
      ("1-6", [1, 3, 4, 5, 6]), ("6", [6]), ("all, 2", [1, 2, 3, 4, 5, 7, 8, 9]), ("2-2", [2]),
    ]
    for (text, numbers) in cases { #expect(PickedNumbers(text, of: 9, leftOut: [2, 6]).numbers == numbers, "\(text)") }
    #expect(PickedNumbers.text(of: [1, 2, 3, 7, 8], leftOut: [2]) == "1-2, 3, 7-8")
    for left in [[2], [1, 9], [4, 5, 6], Array(1...9)] {
      for bits in 0..<512 {
        let numbers = Set((1...9).filter { bits & (1 << ($0 - 1)) != 0 })
        let read = PickedNumbers(PickedNumbers.text(of: numbers, leftOut: Set(left)), of: 9, leftOut: Set(left))
        #expect(read.numbers == numbers && read.problem == nil)
      }
    }
  }

  @Test("What can't be understood is said in one short line")
  func said() {
    let say = Words.english.picking.problem
    #expect(say(.unreadable("x"), 9) == "“x” isn’t a page number.")
    #expect(say(.unreadable("abcdefghijklmnopqrst"), 9) == "“abcdefghijkl…” isn’t a page number.")
    #expect(say(.missing("12"), 9) == "There is no page 12. The last one is 9.")
    #expect(say(.missing("0"), 9) == "There is no page 0. The first one is 1.")
    #expect(say(.missing("12"), 1) == "There is only one page.")
  }
}
