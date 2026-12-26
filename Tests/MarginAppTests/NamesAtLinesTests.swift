import CoreGraphics
import Foundation
import MarginCore
import Testing

@testable import FormReading
@testable import MarginApp

/// Which names are one person, and which typed name belongs to which line.
@Suite("Names at lines to sign")
struct NamesAtLinesTests {
  /// What both questions about two names answer: whether it is certainly the same person, and whether it may be.
  enum Same { case certainly, maybe, no }

  @Test(
    "Two names are certainly one person, may be one, or are two",
    arguments: [
      ("Nora Ellis", "Nora Ellis", .certainly), ("Nora Ellis", "NORA ELLIS", .certainly),
      ("Nora Ellis", "Ellis, Nora", .certainly), ("Nora Ellis", "ELLIS NORA", .certainly),
      ("Zoë Ellis", "Zoe Ellis", .certainly), ("Nora Ellis", "Nora J. Ellis", .certainly),
      ("Nora Jane Ellis", "Nora J. Ellis", .certainly), ("Nora J. Ellis", "Nora Ellis", .certainly),
      // Not enough to sign by itself, and enough not to ask.
      ("Nora Ellis", "N. Ellis", .maybe), ("Nora Ellis", "Ellis, N.", .maybe), ("Nora Ellis", "ELLIS N", .maybe),
      ("Nora Ellis", "Mrs Ellis", .maybe), ("Nora Ellis", "Mrs N. J. Ellis", .maybe),
      ("Nora Ellis", "Dr. Nora Ellis", .maybe), ("Nora Ellis", "Ellis", .maybe), ("Nora Ellis", "Nora", .maybe),
      ("Nora Ellis", "Nora Ellis-Reed", .maybe), ("Nora-Jane Ellis", "Nora Ellis", .maybe),
      ("Ellis, Mrs Nora", "N. J. Ellis", .maybe), ("Anna van Dyk", "van Dyk, A.", .maybe),
      ("Nora Ellis", "Nora Ellis, Quill Homes Ltd", .maybe), ("Zoë Ellis", "Ms Z. ELLIS", .maybe),
      ("John Smith Jr.", "J. Smith Jr", .maybe),
      // Two people.
      ("Nora Ellis", "Tom Ellis", .no), ("Nora Ellis", "Ellis, Tom", .no), ("Nora Ellis", "T. Ellis", .no),
      ("Nora Ellis", "Nora Novak", .no), ("Nora Ellis", "Novak, Nora", .no), ("N. Ellis", "N. Novak", .no),
      ("Nora J. Ellis", "Nora K. Ellis", .no), ("Mr Ellis", "Mrs Ellis", .no), ("Mr Tom Ellis", "Mrs Ellis", .no),
      ("Nora Ellis-Reed", "Tom Ellis-Reed", .no), ("Dr Nora Ellis", "Dr Lena Novak", .no),
      ("John Smith", "John Smith Jr.", .no), ("Anna van Dyk", "Piet van Berg", .no),
      ("N. Ellis", "Ellis Novak", .no), ("Nora Ellis", "Reed", .no), ("Zoë Ellis", "Tom Ellis", .no),
      ("Lena Novak, Quill Homes Ltd", "Sam Reed, Quill Homes Ltd", .no),
    ] as [(String, String, Same)])
  func sameness(one: String, another: String, same: Same) throws {
    let (one, another) = (try #require(SignerName(part: one)), try #require(SignerName(part: another)))
    for (a, b) in [(one, another), (another, one)] {
      #expect(a.isCertainly(b) == (same == .certainly), "certainly: \(a.text), \(b.text)")
      #expect(a.mayBe(b) == (same != .no), "may be: \(a.text), \(b.text)")
    }
  }

  @Test("A company, a title and a number are nobody", arguments: ["Quill Homes Ltd", "Dr.", "12", "", "N."])
  func nobody(text: String) { #expect(SignerName(part: text) == nil) }

  @Test("A text of its own is a name only if it can be nothing else")
  func alone() {
    for name in ["Lena Novak", "Piet van Berg", "N. Ellis"] { #expect(NamesAtLines.isName(name), "\(name)") }
    for text in ["see page 2", "Lena", "24 December 2026", "Quill Homes Ltd", "Nobody keeps anything on the stairs"] {
      #expect(!NamesAtLines.isName(text), "\(text)")
    }
  }

  // MARK: What is printed at a line

  @Test(
    "What forms say at a line to sign is nobody's name, wherever it stands",
    arguments: [
      "Primary Account Holder", "Card Holder", "Policy Holder", "Credit Card Holder", "Key Holder", "Service User",
      "Bill Payer", "Fee Payer", "Next of Kin", "Primary Contact", "Main Contact", "Emergency Contact", "Team Captain",
      "Registered Keeper", "Current Tenant", "Lead Applicant", "Pet Owner", "Property Manager", "Medical Practitioner",
      "Attending Physician", "Company Representative", "Loan Officer", "Notary Public", "Head Coach", "Staff Member",
      "Block Capitals", "BLOCK CAPITALS", "Full Name", "Print Full Name", "Printed Name", "Job Title", "Company Stamp",
      "Digital Signature", "Wet Ink", "Sign Here", "Home Address", "Phone Number", "Membership Number", "Final Step",
      "House Rules", "Photo Consent", "Photo Release", "Medical Consent", "Medical Treatment", "Parental Consent",
      "Consent Form", "Liability Waiver", "Direct Debit", "Payment Details", "Payment Authorisation", "Card Details",
      "Gift Aid", "Data Protection", "Privacy Notice", "Final Declaration", "Your Declaration", "Client Agreement",
      "Terms and Conditions", "Swimming Lessons", "Kit List", "Thank You", "About You", "Office Use Only",
      "Allgemeine Bedingungen", "Conditions Générales", "Autorisation Parentale", "Datos Personales",
      "Consenso Informato",
    ])
  func wordsOfForms(text: String) {
    for place in [Signatory.Beside.label, .caption, .row, .heading] {
      let signer = Signatory.whoSigns(text, place)
      #expect(signer?.names ?? [] == [] && signer?.likelyNames ?? [] == [], "\(place): \(text)")
    }
    for label in ["\(text) Signature", "Signature of \(text)", "Signature (\(text))", "Name (\(text))"] {
      let signer = Signatory.whoSigns(label, .label)
      #expect(signer?.names ?? [] == [] && signer?.likelyNames ?? [] == [], "\(label)")
    }
  }

  @Test(
    "A name that stands alone at a line is one, in whatever language",
    arguments: [
      "Nora Ellis", "NORA ELLIS", "N. Ellis", "J Okafor", "Nora J. Ellis", "Minh Nguyen", "Le Thi Lan", "Nguyen Van An",
      "Ada Okonkwo-Bell", "Ana de la Cruz", "Ay\u{15F}e \u{C7}elik", "\u{C7}. \u{D6}zt\u{FC}rk",
      "Zofia Wi\u{15B}niewska",
      "Siobh\u{E1}n O\u{2019}Brien", "Piet van Berg", "Lu Wei", "Tom Price", "Nora Page", "Nora Black", "Nora Banks",
      "Julia Child",
      "Bill Grant", "June Winter",
    ])
  func realNames(name: String) throws {
    for place in [Signatory.Beside.label, .caption, .row] {
      #expect(Signatory.whoSigns(name, place)?.names == [name], "\(place)")
      #expect(Signatory.whoSigns("Signature: \(name)", place)?.names == [name])
      #expect(Signatory.whoSigns("Tenant: \(name)", place)?.names == [name])
      #expect(Signatory.whoSigns("\(name), tenant", place)?.names == [name])
    }
    // Over a line it is a title as a rule, and what is left of a label isn't sure either.
    #expect(Signatory.whoSigns(name, .heading)?.names ?? [] == [])
    #expect(Signatory.whoSigns("Signature of \(name)", .label)?.names ?? [] == [])
  }

  @Test("A name over a line or in its label only tells that line from another one")
  func likelyNames() {
    #expect(Signatory.whoSigns("Tenant: Nora Ellis", .heading)?.likelyNames == ["Nora Ellis"])
    #expect(Signatory.whoSigns("Signature of Lena Novak", .label)?.likelyNames == ["Lena Novak"])
    #expect(Signatory.whoSigns("Signature of Lena Novak", .label)?.words == nil)
  }

  @Test("The words at a line say who signs also if they name no known party")
  func wordsAtLines() {
    for (text, words) in [
      ("Landlord/Agent Signature", "Landlord or Agent"), ("Physician Signature", "Physician"),
      ("Partner\u{2019}s signature", "Partner"), ("Your partner\u{2019}s signature", "Partner"),
      ("Signature of the property manager", "Property manager"), ("Beekeeper\u{2019}s signature", "Beekeeper"),
      ("Signature of a teacher", "Teacher"), ("Your signature", "Your signature"), ("Notary Public", "Notary Public"),
      ("Taxpayer", "Taxpayer"), ("Line manager", "Manager"), ("For the band", "Band"),
      ("Le prestataire", "Prestataire"), ("Approved by head of department", "Head of department"),
      ("School signature and stamp", "School"), ("For the school", "School"),
    ] {
      let signer = Signatory.whoSigns(text, .label)
      #expect(signer?.words == words && signer?.party == nil, "\(text): \(String(describing: signer))")
    }
    for text in [
      "Signature", "Signature and date", "Sign here", "Final signature", "Signature for swimming",
      "Signature for photos",
      "Digital signature", "Authorised signature", "Second signature", "Applicant declaration",
      "Photo release signature",
      "Signature (Block Capitals)", "Relationship to patient", "Staff no.", "Phone of the owner",
      "Supervisor\u{2019}s name",
      "For staff use only", "Signature of approval",
    ] {
      for place in [Signatory.Beside.label, .caption] {
        #expect(Signatory.whoSigns(text, place)?.words == nil, "\(text)")
      }
    }
    #expect(Signatory.whoSigns("Supervisor", .heading)?.words == "Supervisor")
    #expect(Signatory.whoSigns("Volunteer Handbook", .heading)?.words == nil)
  }

  @Test(
    "Two captions are for the same person, for two, or nobody can tell",
    arguments: [
      ("Physician", "Physician\u{2019}s signature", .same), ("Card holder", "Cardholder", .unclear),
      ("Owner", "Vehicle owner", .unclear), ("Property manager", "Manager", .unclear), ("Tenant", "Tenant 2", .unclear),
      ("Tenant", "Tenant or occupier", .unclear), ("Applicant", "Signature of a new applicant", .unclear),
      ("Tenant", "Landlord or agent", .different), ("Patient", "Physician", .different),
      ("Taxpayer", "Spouse", .different), ("Your signature", "Spouse", .different),
      ("Patient", "Patient\u{2019}s representative", .different), ("Disclosing party", "Receiving party", .different),
      ("First party", "Second party", .different), ("Company representative", "Company director", .different),
    ] as [(String, String, Blank.Sameness)])
  func captions(one: String, another: String, same: Blank.Sameness) throws {
    let (one, another) = (try #require(SignerCaption(one)), try #require(SignerCaption(another)))
    #expect(one.isSame(as: another) == same && another.isSame(as: one) == same)
  }

  @Test(
    "Whoever signs alone, with their name in Yours, isn't told on any ordinary form that the line is somebody else's")
  func ordinaryEnds() async throws {
    let sure = "I confirm that what I have written above is true and that I have read the rules of the house."
    var ends: [(name: String, print: (Print) -> Void)] = []
    for heading in [
      "Photo Consent", "Medical Consent", "Declaration", "Direct Debit", "House Rules", "Card Details", "Terms of Use",
      "Emergency Contact", "Photo Release", "Parental Consent", "Liability Waiver", "Final Step", "Gift Aid",
      "Payment Details", "Data Protection",
    ] {
      ends.append(
        (
          "\(heading), a sentence",
          { page in
            page.write(heading, 54, 250, 11, bold: true)
            page.write(sure, 54, 268)
            page.row("Signature", 310)
          }
        ))
      ends.append(
        (
          "\(heading), in front",
          { page in
            page.write(heading, 54, 270, 11, bold: true)
            page.row("Signature", 310)
          }
        ))
      ends.append(
        (
          "\(heading), under",
          { page in
            page.write(heading, 54, 260, 11, bold: true)
            page.line(54, 300, 260)
            page.write("Signature", 54, 312, 9)
          }
        ))
    }
    for asked in [
      "Name (Block Capitals)", "Name (BLOCK CAPITALS)", "Print Name", "Name in Block Capitals",
      "Full Name (Please Print)",
      "Print Full Name", "Job Title", "Printed Name", "Relationship to Child", "Home Address", "Phone Number",
      "Membership Number",
    ] {
      ends.append(
        (
          "\(asked), rows",
          { page in
            page.write(sure, 54, 260)
            page.row("Signature", 300)
            page.row(asked, 330, line: 220, to: 460)
            page.row("Date", 360)
          }
        ))
      ends.append(
        (
          "\(asked), beside",
          { page in
            page.write(sure, 54, 260)
            for (x, text) in [(CGFloat(54), "Signature"), (300, asked)] {
              page.line(x, 300, 200)
              page.write(text, x, 312, 9)
            }
          }
        ))
      for order in [["Signature", asked], [asked, "Signature"]] {
        ends.append(
          (
            "\(order.joined(separator: " over "))",
            { page in
              page.write(sure, 54, 240)
              for (y, text) in zip([CGFloat(280), 330], order) {
                page.line(54, y, 260)
                page.write(text, 54, y + 12, 9)
              }
            }
          ))
      }
    }
    for who in [
      "Cardholder", "Card Holder", "Account Holder", "Primary Account Holder", "Policy Holder", "Volunteer", "Patient",
      "Member", "Responsible Party", "Service User", "Applicant", "Authorized", "Participant", "Parent/Guardian",
      "Employee", "Pet Owner", "Vehicle Owner", "Student", "Lead Applicant", "Bill Payer", "Fee Payer", "Next of Kin",
      "Primary Contact", "Main Contact", "Key Holder", "Credit Card Holder", "Team Captain", "Registered Keeper",
      "Current Tenant",
    ] {
      ends.append(
        (
          "\(who) Signature",
          { page in
            page.write(sure, 54, 260)
            page.line(54, 300, 260)
            page.write("\(who) Signature", 54, 312, 9)
          }
        ))
      ends.append(
        (
          "Signature of \(who)",
          { page in
            page.write(sure, 54, 260)
            page.row("Signature of \(who)", 300, line: 240, to: 470)
          }
        ))
    }
    let paper = printed(
      ends.map { end in
        { page in
          page.write("Riverside Pool", 54, 80, 22)
          page.text(110)
          end.print(page)
        }
      })
    let pages = Packet(try SourceFile(contents: paper, from: URL(filePath: "/nowhere/ends.pdf"))).pages
    #expect(pages.count == 151)
    let finder = FormFinder()
    var (lines, said) = (0, [String]())
    for (end, page) in zip(ends, pages) {
      for blank in try await finder.read(page, isAsked: true).blanks where blank.kind == .signature {
        lines += 1
        let names = (blank.signer?.names ?? []) + (blank.signer?.likelyNames ?? [])
        if !names.isEmpty { said.append("\(end.name): \(names)") }
      }
    }
    #expect(lines >= 151 && said.isEmpty, "\(lines) lines, \(said)")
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
