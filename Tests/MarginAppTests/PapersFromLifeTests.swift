import DeskKit
import FormReading
import Foundation
import MarginCore
import Testing

@testable import MarginApp

/// A paper as people get it: who signs there, what is offered, and what is counted, before and after the first signature.
struct PaperFromLife: CustomTestStringConvertible {
  var testDescription: String
  let paper: Data
  /// The name that is kept in *Yours*.
  var keptName: String?
  /// The party at each line, in the order of reading. *?* where something may say who signs, and *-* where nothing does.
  let who: [String]
  /// The lines that are offered to be signed all at once.
  let before: [Int]
  /// The line that is signed by hand, and what is so then.
  let signs: Int
  let after: [Int]
  /// The lines that are still counted, and those of somebody else. Every other one is signed.
  let counted: [Int]
  let others: [Int]
}

@Suite struct PapersFromLifeTests {
  private static func rows(_ page: Print, _ words: [String], from y: CGFloat, apart: CGFloat = 30) {
    for (index, row) in words.enumerated() { page.row(row, y + CGFloat(index) * apart, line: 200) }
  }

  static let papers: [PaperFromLife] = [
    PaperFromLife(
      testDescription: "A lease that the tenant signs on three pages, the landlord and a witness on the last",
      paper: Papers.lease(), who: ["Tenant", "Tenant", "Tenant", "Landlord", "Witness"], before: [], signs: 0,
      after: [1, 2], counted: [1, 2], others: [3, 4]),
    PaperFromLife(
      testDescription: "The same lease with Nora's name on it, and in Yours", paper: Papers.lease(tenant: "Nora Ellis"),
      keptName: "Nora Ellis", who: ["Tenant", "Tenant", "Tenant", "Landlord", "Witness"], before: [0, 1, 2], signs: 2,
      after: [0, 1], counted: [0, 1], others: [3, 4]),
    PaperFromLife(
      testDescription: "The lease of an office with three lines for tenants", paper: Papers.threeTenants(),
      who: ["Witness", "Landlord", "Tenant", "Tenant", "Tenant"], before: [], signs: 2, after: [], counted: [3, 4],
      others: [0, 1]),
    PaperFromLife(
      testDescription: "Two flatmates with numbers on two pages, and the landlord", paper: Papers.shared(),
      who: ["Tenant 1", "Tenant 2", "Tenant 1", "Tenant 2", "Landlord"], before: [], signs: 1, after: [3],
      counted: [3], others: [0, 2, 4]),
    PaperFromLife(
      testDescription: "Consent to treatment, signed by a parent", paper: Papers.consent(),
      who: ["Patient", "Parent or guardian"], before: [], signs: 1, after: [], counted: [], others: [0]),
    PaperFromLife(
      testDescription: "A contract of work, with the name of the employee in Yours", paper: Papers.employment(),
      keptName: "Nora Ellis", who: ["Employer", "Employee"], before: [1], signs: 1, after: [], counted: [],
      others: [0]),
    PaperFromLife(
      testDescription: "A tax form with one line", paper: Papers.taxForm(), who: ["?"], before: [0], signs: 0,
      after: [],
      counted: [], others: []),
    PaperFromLife(
      testDescription: "A form that asks for a signature on each page and says no more", paper: Papers.unnamed(),
      who: ["-", "-", "-"], before: [0, 1, 2], signs: 0, after: [1, 2], counted: [1, 2], others: []),
    PaperFromLife(
      testDescription: "An agreement of two people, with two lines that say no more, and one on the page before",
      paper: printed([
        { $0.row("Signature", 300) },
        { page in
          page.text(110)
          for x in [CGFloat(54), 330] {
            page.line(x, 300, 220)
            page.write("Signature", x, 312, 9)
          }
        },
      ]), who: ["-", "-", "-"], before: [], signs: 1, after: [0], counted: [0, 2], others: []),
    PaperFromLife(
      testDescription: "A camp that wants three consents of a parent on one page",
      paper: printed([
        { page in
          for (index, head) in ["Photos", "Doctor", "Swimming"].enumerated() {
            let y = 160 + CGFloat(index) * 94
            page.write(head, 54, y, 10, bold: true)
            page.write("I agree to this for the whole week.", 54, y + 16)
            page.line(54, y + 46, 260)
            page.write("Parent\u{2019}s signature", 54, y + 58, 9)
          }
        }
      ]), who: ["Parent", "Parent", "Parent"], before: [], signs: 0, after: [], counted: [1, 2], others: []),
    PaperFromLife(
      testDescription: "A briefing that everybody signs in a table, with one's own name in Yours",
      paper: printed([
        { page in
          page.write("Safety briefing", 54, 80, 22)
          page.table(
            140, [54, 200, 350, 540],
            [
              ["Name", "Company", "Signature"], ["Nora Ellis", "Holm Parcels", ""], ["Sam Reed", "Holm Parcels", ""],
              ["Olive Penn", "Norwood Cranes", ""],
            ])
        }
      ]), keptName: "Nora Ellis", who: ["?", "?", "?"], before: [0], signs: 0, after: [], counted: [1, 2], others: []),
    PaperFromLife(
      testDescription: "A contract of two companies, each signed with a stamp",
      paper: printed(
        ["Holm Parcels Ltd", "Norwood Rowing Club"].map { firm in
          { page in
            page.text(110)
            page.write("For \(firm)", 54, 200, 10, bold: true)
            page.line(54, 250, 260)
            page.write("Signature and stamp", 54, 262, 9)
          }
        }), who: ["?", "?"], before: [], signs: 0, after: [], counted: [1], others: []),
    PaperFromLife(
      testDescription: "A room let to somebody whom no list knows, with both on page 1 as well",
      paper: printed([
        { page in
          page.text(120)
          page.row("Landlord\u{2019}s signature", 260, line: 200)
          page.row("Boarder\u{2019}s signature", 300, line: 200)
        },
        { page in
          for (index, party) in ["LANDLORD", "BOARDER"].enumerated() {
            let y = 170 + CGFloat(index) * 160
            page.write(party, 54, y, 10, bold: true)
            rows(page, ["Signature", "Print name", "Address", "Date"], from: y + 30)
          }
        },
      ]), who: ["Landlord", "?", "Landlord", "?"], before: [], signs: 2, after: [0], counted: [0, 1, 3], others: []),
    PaperFromLife(
      testDescription: "A deed that the giver and a witness for each side sign",
      paper: printed([
        { page in
          page.text(110, 2)
          for (index, party) in ["Donor", "Recipient"].enumerated() {
            let y = 180 + CGFloat(index) * 240
            rows(
              page, ["\(party)\u{2019}s signature", "Date", "Witness signature", "Witness name", "Witness address"],
              from: y, apart: 32)
          }
        }
      ]), who: ["Donor", "Witness", "Recipient", "Witness"], before: [], signs: 1, after: [], counted: [3],
      others: [0, 2]),
  ]

  @Test("Who is there, what is offered and what is counted", arguments: papers)
  func fromLife(_ life: PaperFromLife) async throws {
    let file = try SourceFile(contents: life.paper, from: URL(filePath: "/nowhere/Paper.pdf"))
    var lines: [Signers.Line] = []
    for page in Packet(file).pages {
      for blank in try await FormFinder().read(page, isAsked: true).blanks
      where blank.kind == .signature && !blank.isOptional {
        lines.append(
          Signers.Line(place: BlankPlace(page: page.id, blank: blank.id), signer: blank.signer, area: blank.area))
      }
    }
    let who = lines.map { $0.signer.map { $0.party ?? "?" } ?? "-" }
    #expect(who == life.who, "\(lines.map(\.signer))")
    try #require(lines.count == life.who.count)
    let places = lines.map(\.place)
    func signers() -> Signers { Signers(lines, dates: [], names: life.keptName.map { [$0] } ?? []) }
    #expect(signers().own == life.before.map { places[$0] })
    lines[life.signs].state = .signed
    #expect(signers().own == life.after.map { places[$0] })
    #expect(signers().waiting == life.counted.map { places[$0] })
    #expect(signers().others == Set(life.others.map { places[$0] }))
  }
}
