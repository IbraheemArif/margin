import DeskKit
import Foundation
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

/// What is printed on every copy of a form is nobody's: its number, its edition, the laws it goes by, where it is sent, and
/// the words that ask for somebody. So nothing at all is ticked in an empty one.
@Suite("Empty forms")
struct EmptyFormsTests {
  /// Everything that is ticked from the beginning.
  private static func ticked(_ pages: [Page], with reader: any PageReading) async throws -> [String] {
    try await PrivateFinder.details(in: pages, with: reader).filter(\.beginsOn).map { "\($0.kind) \($0.text)" }
  }

  private static func ticked(_ lines: String...) async throws -> [String] {
    let reader = try LinesOfText([lines])
    return try await ticked(reader.pages, with: reader)
  }

  @Test(
    "The number of a form, its edition, the laws it goes by and its own words are nobody's",
    arguments: [
      "OMB Control No. 2502–0204", "OMB No. 1545-0074", "OMB Approval No.: 0938-0581", "Form Approved OMB# 2900-0001",
      "Form W-9 (Rev. 3-2024)", "Cat. No. 10231X", "Form HUD–90105–A (12/2007)", "24 C.F.R. § 5.360", "42 U.S.C. 1437f",
      "Previous editions are obsolete. Page 1 of 21", "See pages 1494–1497 of the notice.", "Pub. L. 104–193",
      "Form 1098 (home mortgage interest), 1098-E (student loan interest), 1098-T (tuition)",
      "Your account2 must be open for a 90-day period.", "Form 3920 3920",
      "Go to IRS.gov/W4App or www.example.gov/ss-5.pdf", "You were born before January 2, 1961",
      "If you were born on or after 1 January 2008, stop here.", "Prov./Terr./State",
      "Address change. Generally, you tell us within 30 days.", "The IRS offers a Roth IRA, Archer MSA, or HSA.",
      "Section (C)(iii) of part XIV",
      "Note for ITIN applicant: Enter your individual name as it was entered on your form.",
      "DHS Form I-9 (08/01/23) OMB No.1615-0047 Expires 07/31/2026", "T4 (23) Protected B when completed",
      "CMS-1500 (02-12) APPROVED BY NATIONAL UNIFORM CLAIM COMMITTEE (NUCC) 02/12", "SF 424A (Rev. 7-97)",
      "DD FORM 214, FEB 2000", "NSN 7540-01-152-8069", "P45(Online) Part 1 HMRC 10/08", "Cerfa N° 11580*05",
      "Vordruck Nr. 034001 ESt 1 A 2025", "Form FL-100 [Rev. January 1, 2020] Judicial Council of California",
      "Family Code, §§ 297, 299, 400(a), 2330", "Item No. 88231-04", "Schedule C (Form 1040) 2025",
      "SS-5 (12-2023) UF Discard Prior Editions", "Doc. ID 4417-FR rev B",
      "HIPAA Authorization pursuant to 45 CFR 164.508",
      "Internal Revenue Service, Tax Products Coordinating Committee, 1111 Constitution Ave. NW, Washington, DC 20224.",
      "Comments to: Office of Information and Regulatory Affairs, 725 17th Street NW, Washington, DC 20503",
      "Call 1-800-155-1040 if you need help.", "Employer(s) Name(s) and Address(es)", "Date(s) of Birth of Child(ren)",
      "Tenant’s Initials ______ Landlord’s Initials ______", "Individual/sole proprietor or single-member LLC",
      "Requester’s name and address (optional)", "Mr/Mrs/Ms/Miss/Other", "Nom et prénom(s) de l’enfant",
      "Don’t send cash. Can’t find it? See Instructions.",
    ])
  func words(_ line: String) async throws {
    let ticked = try await Self.ticked(line)
    #expect(ticked.isEmpty, "\(ticked)")
  }

  @Test(
    "A label for one or for several asks like the word without that, and is nobody itself",
    arguments: [
      "Tenant(s): ____________", "The Landlord leases to the Tenant(s) unit number:", "Owner(s) of the property",
      "Borrower(s)", "Child(ren) living with you", "Signature(s) of the applicant(s)", "Applicant(s) name",
      "Mieter(in)",
      "Mieter/in", "Arbeitnehmer*innen", "Locataire(s)",
    ])
  func choices(_ line: String) async throws {
    let ticked = try await Self.ticked(line)
    #expect(ticked.isEmpty, "\(ticked)")
  }

  @Test("Whoever stands behind such a label is somebody")
  func answers() async throws {
    for label in ["Tenant(s):", "Mieter/in:", "Applicant(s) name:"] {
      #expect(try await Self.ticked("\(label) Ottilie Qvarn") == ["name Ottilie Qvarn"], "\(label)")
    }
  }

  @Test("A code of nine digits belongs to its address, whatever the dash, and is never a number by itself")
  func americanCodes() async throws {
    for dash in ["-", "–", "\u{2011}"] {
      let line = "Nora Ellis, 451 Alder St SW, Room 8210, Washington, DC 20410\(dash)5000."
      let found = try await LinesOfText([[line]]).details().filter { $0.kind == .address || $0.kind == .number }
      #expect(found.map(\.kind) == [.address], "\(found.map(\.text))")
      #expect(found.first?.text.hasSuffix("DC 20410\(dash)5000") == true, "\(found.map(\.text))")
      for line in ["ZIP 20410\(dash)5000", "Washington, DC 20410\(dash)5000", "New Mexico 88099\(dash)1234"] {
        let kinds = try await LinesOfText([[line]]).details().map(\.kind)
        #expect(!kinds.contains(.number), "\(line)")
      }
      // What a word processor makes of a dash changes nothing about a number either.
      let kinds = try await LinesOfText([["He has 987\(dash)65\(dash)4321 there"]]).details().map(\.kind)
      #expect(kinds == [.tax], "\(dash)")
    }
  }

  @Test("What an office has for everybody begins off, and what somebody has stays ticked")
  func offices() async throws {
    let form =
      "Officer, Department of Housing, Office of Research, 451 7th St SW, Room 8210, Washington, DC 20410-5000."
    #expect(try await Self.ticked(form).isEmpty)
    #expect(try await Self.ticked("Write to help@example.gov, abuse@example.com or no-reply@example.com").isEmpty)
    let person = try await Self.ticked(
      "Nora Ellis, 451 Alder St SW, Washington, DC 20410-5000", "nora.ellis@example.com")
    #expect(person.count == 3, "\(person)")
    // Where somebody lives is theirs, also in the line behind an office.
    for line in [
      "Department of Biology. Home: 14 Alder Lane, Hexham", "Office of Research, Ottilie Qvarn, 14 Alder Lane, Hexham",
    ] {
      let home = try await Self.ticked(line)
      #expect(home.contains { $0.hasPrefix("address 14 Alder Lane") }, "\(home)")
    }
  }

  @Test("A mailbox of an authority begins off, and whoever works there is somebody, in every country")
  func mail() async throws {
    for domain in [
      "example.gov", "dmv.example.gov", "example.gov.uk", "example.gc.ca", "example.gouv.fr", "example.bund.de",
    ] {
      for desk in ["info", "help", "phishing", "public.affairs", "tax-forms", "no-reply"] {
        let ticked = try await Self.ticked("Write to \(desk)@\(domain) today")
        #expect(ticked.isEmpty, "\(ticked)")
      }
      for person in ["nora.ellis", "nellis", "n.ellis", "ellis", "nora", "ellisn2", "qvarn-info"] {
        let ticked = try await Self.ticked("Write to \(person)@\(domain) today")
        #expect(ticked == ["email \(person)@\(domain)"], "\(ticked)")
      }
    }
    // Elsewhere the same words can be one person's.
    #expect(try await Self.ticked("hello@example.com", "info@example.com").count == 2)
    #expect(try await Self.ticked("no-reply@example.com").isEmpty)
  }

  @Test("In the empty forms that we have nothing is ticked")
  func ours() async throws {
    // The practice form has a card number on it, for trying out how something is blacked out.
    let forms: [(name: String, data: Data, ticked: [String])] = [
      ("form", Papers.form(), []), ("traps", Papers.traps(), []), ("long form", Papers.longForm(3), []),
      ("practice form", try PracticePage.pdf(Words.english.practice), ["number 4071 5520 8836"]),
    ]
    for form in forms {
      let pages = Packet(try SourceFile(contents: form.data, from: URL(filePath: "/nowhere/\(form.name).pdf"))).pages
      let ticked = try await Self.ticked(pages, with: PDFKitReader())
      #expect(ticked == form.ticked, "\(form.name)")
    }
  }

  private static let folder = ProcessInfo.processInfo.environment["MARGIN_FORMS"].map { URL(filePath: $0) }

  /// Real ones aren't ours to hand on. `MARGIN_FORMS` is a folder with some, such as those of a tax office.
  @Test("In real empty forms nothing is ticked either", .enabled(if: folder != nil))
  func real() async throws {
    let files = try FileManager.default.contentsOfDirectory(at: #require(Self.folder), includingPropertiesForKeys: nil)
      .filter { $0.pathExtension == "pdf" }
    #expect(!files.isEmpty)
    for file in files.sorted(by: { $0.path < $1.path }) {
      let ticked = try await Self.ticked(Packet(try SourceFile(opening: file)).pages, with: PDFKitReader())
      #expect(ticked.isEmpty, "\(file.lastPathComponent): \(ticked)")
    }
  }
}
