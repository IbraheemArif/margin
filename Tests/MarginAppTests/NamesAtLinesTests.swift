import CoreGraphics
import FormReading
import Foundation
import MarginCore
import Testing

@testable import MarginApp

/// Which names are one person, and which typed name belongs to which line.
@Suite("Names at lines to sign")
struct NamesAtLinesTests {
  @Test(
    "Two names can be one person if they have a word in common that is no title and no company",
    arguments: [
      ("Nora Ellis", "Ms N. Ellis", true), ("Nora Ellis", "ELLIS, Nora", true), ("Nora Ellis-Reed", "Nora Ellis", true),
      ("Zoë Novák", "Zoe Novak", true), ("Nora Ellis", "Lena Novak", false), ("Dr Nora Ellis", "Dr Lena Novak", false),
      ("Mr. A. Reed", "Mr. A. Novak", false), ("Anna van Dyk", "Piet van Berg", false),
      ("Lena Novak, Quill Homes Ltd", "Sam Reed, Quill Homes Ltd", false),
    ])
  func sameness(one: String, another: String, isSame: Bool) throws {
    let (one, another) = (try #require(NameSaid(one)), try #require(NameSaid(another)))
    #expect(one.canBe(another) == isSame && another.canBe(one) == isSame)
  }

  @Test("A company, a title and a number are nobody", arguments: ["Quill Homes Ltd", "Dr.", "12", "", "N."])
  func nobody(text: String) { #expect(NameSaid(text) == nil) }

  @Test("A text of its own is a name only if it can be nothing else")
  func alone() {
    for name in ["Lena Novak", "Piet van Berg", "N. Ellis"] { #expect(NameSaid.isAlone(name), "\(name)") }
    for text in ["see page 2", "Lena", "24 December 2026", "Quill Homes Ltd", "Nobody keeps anything on the stairs"] {
      #expect(!NameSaid.isAlone(text), "\(text)")
    }
  }

  private func place(_ id: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat = 200) -> NamesAtLines.Place {
    NamesAtLines.Place(id: id, area: CGRect(x: x, y: y, width: width, height: 20))
  }

  @Test("A name belongs to the line in its row, or else to the one right over or under it")
  func owners() {
    // Beside each other: signature, name.
    #expect(
      NamesAtLines.owners(
        of: [place("n", 300, 500), place("m", 300, 440)], among: [place("a", 60, 500), place("b", 60, 440)])
        == ["n": "a", "m": "b"])
    // Under each line.
    #expect(
      NamesAtLines.owners(
        of: [place("n", 60, 470), place("m", 60, 410)], among: [place("a", 60, 500), place("b", 60, 440)])
        == ["n": "a", "m": "b"])
    // Over each line.
    #expect(
      NamesAtLines.owners(
        of: [place("n", 60, 530), place("m", 60, 470)], among: [place("a", 60, 500), place("b", 60, 440)])
        == ["n": "a", "m": "b"])
    // Two columns, and a name at the top of the form that is far from any line.
    #expect(
      NamesAtLines.owners(
        of: [place("n", 60, 470), place("m", 320, 470), place("far", 60, 700)],
        among: [place("a", 60, 500), place("b", 320, 500)]) == ["n": "a", "m": "b"])
  }

  // MARK: What a typed name holds back

  private typealias Line = Signers.Line
  private func line(_ page: Int, _ party: String?, typed: String?, _ state: Line.State = .empty) -> Line {
    let id = UUID(uuidString: "00000000-0000-0000-0000-00000000000\(page)") ?? UUID()
    return Line(
      place: BlankPlace(page: id, blank: "\(party ?? "")\(typed ?? "")"),
      signer: party.map { Blank.Signer(party: $0) }, typed: typed.map { [$0] } ?? [],
      area: CGRect(x: 60, y: 300, width: 200, height: 20), state: state)
  }

  @Test(
    "Lines at which two people typed their names are never signed along with each other", arguments: [nil, "Tenant"])
  func typedNamesHoldBack(party: String?) {
    let two = [line(1, party, typed: "Nora Ellis"), line(2, party, typed: "Lena Novak")]
    #expect(Signers(two, dates: [], names: []).own.isEmpty, "nobody has signed, and two people sign")
    let begun = [
      line(1, party, typed: "Nora Ellis", .signed), line(2, party, typed: "Lena Novak"),
      line(3, party, typed: "Nora Ellis"),
    ]
    #expect(Signers(begun, dates: [], names: []).own == [begun[2].place])
    // A third line that names nobody can be for either of them.
    let open = [
      line(1, party, typed: "Nora Ellis", .signed), line(2, party, typed: "Lena Novak"), line(3, party, typed: nil),
    ]
    #expect(Signers(open, dates: [], names: []).own.isEmpty)
    // The same name everywhere is one person, as if none was typed.
    let one = [line(1, party, typed: "Nora Ellis"), line(2, party, typed: "Nora Ellis"), line(3, party, typed: nil)]
    #expect(Signers(one, dates: [], names: []).own.count == 3)
  }
}
