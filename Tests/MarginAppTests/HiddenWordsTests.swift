import CoreGraphics
import Foundation
import Testing

@testable import MarginApp
@testable import MarginCore

/// What is looked for, on real pages: in cells, in letters that stand far apart, in scans and in the names of files. What
/// counts as a name is in `TellingTests`.
extension HiddenTests {
  @Test(
    "It is called by what was covered, and if only a part of it is left, by that part",
    arguments: [
      (
        "Nora Ellis, Senior Designer", "Signed for Nora Ellis in spring",
        "Page 2 still says “Nora Ellis”, a part of what"
      ),
      ("Nora Ellis", "Ms Ellis has paid", "Page 2 still says “Ellis”, a part of what you blacked out."),
      ("Nora Ellis", "Signed for N. Ellis", "Page 2 still says “N. Ellis”, a part of what you blacked out."),
      (
        "Tenant: Nora Ellis, born 9 June 1994", "for Ellis, Nora",
        "“Nora Ellis” is blacked out, but page 2 still says it."
      ),
      ("Account number 4417 1234 5678", "from 441712345678", "“4417 1234 5678” is blacked out, but page 2 still says"),
      ("Email: grace.young@mail.com", "to grace.young@mail.com", "“grace.young@mail.com” is blacked out, but page 2"),
      ("Passport AB 123 456", "AB 123 456 was checked", "“AB 123 456” is blacked out, but page 2 still says it."),
      (
        "Nora Ellis and Olive Hart", "for Nora Ellis and Olive Hart",
        "Some things are blacked out, but page 2 still says them."
      ),
    ])
  func isCalled(_ covered: String, _ other: String, _ message: String) async throws {
    let desk = try CoverDesk(covered, other)
    try await desk.dragLine()
    let question = try await desk.question()
    #expect(question?.hasPrefix(message) == true, "\(question ?? "nothing"), black: \(desk.black)")
    await desk.close()
  }

  @Test("Two people over their lines for signing are two people, and the words of a row belong to its cells")
  func cells() async throws {
    for (left, right) in [("Peter Miller", "Susan Clark"), ("Grace Young", "Mathematics"), ("Mark Wood", "Ottawa")] {
      let desk = try CoverDesk(
        CoverDesk.pdf([[(left, 72, 700), (right, 330, 700)], [("Signed for \(left) in spring", 72, 700)]]))
      try await desk.dragLine()
      #expect(try await desk.question()?.hasPrefix("“\(left)” is blacked out") == true, "\(desk.black)")
      await desk.close()
    }
  }

  @Test("A name in letters that stand far apart is found where they don't", arguments: [1.5, 2, 4, 9] as [CGFloat])
  func spreadLetters(_ spacing: CGFloat) async throws {
    for name in ["NORA ELLIS", "GRACE YOUNG"] {
      let desk = try CoverDesk(name, "Signed for \(name.capitalized) in spring", spacing: spacing)
      try await desk.dragLine()
      #expect(try await desk.question() != nil, "\(desk.black)")
      await desk.close()
    }
  }

  @Test("A name in two lines of a cell is found, whichever of the pages has it so", arguments: [false, true])
  func linesOfACell(_ isScan: Bool) async throws {
    func table(_ first: String, _ second: String) -> [CoverDesk.Print] {
      [
        ("Tenant", 72, 740), ("What for", 180, 740), ("Paid", 330, 740), (first, 72, 700),
        ("Rent for the month", 180, 700), ("1 May", 330, 700), (second, 72, 686), ("of May and heating", 180, 686),
        ("in cash", 330, 686),
      ]
    }
    let sentence: [CoverDesk.Print] = [("Signed for Nora Ellis in spring", 72, 700)]
    let desk = try CoverDesk(CoverDesk.pdf([table("Nora", "Ellis"), sentence], isScan: isScan))
    try await desk.dragLine(at: 700, to: 110)
    try await desk.dragLine(at: 686, to: 110)
    #expect(try await desk.question(only: nil)?.contains("“Nora Ellis”") == true, "\(desk.black)")
    await desk.close()
    let other = try CoverDesk(
      CoverDesk.pdf([[("Nora Ellermann", 72, 700)], table("Nora Eller-", "mann")], isScan: isScan))
    try await other.dragLine()
    #expect(try await other.question() != nil)
    await other.close()
  }

  @Test(
    "The name of a file says nothing of a number, an address or a person, however much was covered with it",
    arguments: [
      ("Account 4417 1234 5678", "Statement 441712345678", "Statement"),
      ("Email grace.young@mail.com", "Letter to grace.young@mail.com", "Letter"),
      ("Date of birth 9 June 1994", "Born 9 June 1994", "Born"), ("N O R A   E L L I S", "Nora Ellis CV", "CV"),
      ("Nora Ellis          Toronto          Paid", "Nora Ellis lease", "Lease"),
      ("Smith", "The Smiths lease", "The lease"),
      ("Sean O’Brien", "Lease OBrien", "Lease"), ("Anna Smith-Jones", "Lease Jones", "Lease"),
    ])
  func namesOfFiles(_ covered: String, _ name: String, _ clean: String) async throws {
    let desk = try CoverDesk(covered, "Nothing", name: name)
    try await desk.dragLine()
    #expect(try await desk.question() == nil)
    let hidden = Hidden.now(in: desk.model.packet)
    #expect(hidden.cleaned(name, orElse: "Document").text == clean, "\(desk.black)")
    await desk.close()
  }
}
