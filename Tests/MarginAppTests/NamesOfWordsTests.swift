import Foundation
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

/// *Olive Hart* and *Mark Wood* are people, *Rose Garden* and *Grace Period* aren't, and everybody uses each of the words.
/// What stands around them says which it is.
@Suite("Names made of words, and shops that nobody calls a company")
struct NamesOfWordsTests {
  /// Between two paragraphs, so that the page is one of a letter.
  private static func found(_ lines: [String], _ kind: PrivateKind = .name) async throws -> [String] {
    try await LinesOfText([
      ["The heating was mended in the spring and the garden is for everybody who lives in the house.", ""] + lines
        + ["", "", "Nothing else has to be done there before the summer, and we will write to you again."]
    ]).details().filter { $0.kind == kind }.flatMap(\.places).map(\.text)
  }

  private static let names = [
    "Olive Hart", "Mark Wood", "Olive Whitlock", "Rose Baker", "Grace Young", "Frank Stone", "Bill Cook", "Will Carter",
    "Joy Bell", "Faith Green", "Hope Winter", "Dawn Marsh", "Ivy Church", "Daisy Field", "Jack Frost", "Guy Fox",
    "Amber Rice", "Ruby Snow", "Pearl Rivers", "Penny Lane", "Violet Knight", "Lily Brown", "Anna Hill", "Emma Wood",
  ]
  private static let beside: [@Sendable (String) -> [String]] = [
    { ["Nora Ellis and \($0)"] }, { ["\($0) and Nora Ellis"] },
    { ["Those present were Nora Ellis, \($0) and Tom Zelbrod."] },
    { ["Nora Ellis\t\t\($0)"] }, { ["Nora Ellis", $0, "Priya Raman"] }, { ["Signed for \($0) in spring"] },
  ]

  @Test("Beside somebody, between two others, and where somebody signs, each of them is found", arguments: names)
  func people(_ name: String) async throws {
    for make in Self.beside {
      let found = try await Self.found(make(name))
      #expect(found.contains { $0.contains(name) }, "\(make(name)): \(found)")
    }
  }

  @Test(
    "In a sentence and right behind somebody it needs a first name that is known",
    arguments: [
      "Olive Hart", "Mark Wood", "Rose Baker", "Grace Young", "Bill Cook", "Dawn Marsh", "Penny Lane", "Anna Hill",
    ])
  func known(_ name: String) async throws {
    for line in ["We talked with \(name) about the garden and what is to be done there.", "Nora Ellis, \(name)"] {
      let found = try await Self.found([line])
      #expect(found.contains { $0.contains(name) }, "\(line): \(found)")
    }
  }

  @Test(
    "Headings, places, months, goods and firms are nobody",
    arguments: [
      "Rose Garden", "Grace Period", "Mark Scheme", "Bill Payment", "Will Power", "Grant Agreement", "Hope Street",
      "Ivy League", "Art Gallery", "Pearl Harbor", "May Day", "June Meeting", "August Report", "Carol Service",
      "Christian Church", "Georgia Power", "Virginia Beach", "Jordan River", "Madison Avenue", "Olive Oil",
      "Olive Grove", "Annual Report", "Security Deposit", "Kitchen Window",
    ])
  func things(_ thing: String) async throws {
    for lines in [
      ["We talked about the \(thing) at some length and then went home."], [thing],
      [
        "Name\tWhat\tHow many", "Nora Ellis\t\(thing)\t12", "Priya Raman\t\(thing)\t4",
        "Peder Zelbrod\tGarden chair\t3",
      ],
    ] {
      let found = try await Self.found(lines)
      #expect(!found.contains { $0.contains(thing) }, "\(lines): \(found)")
    }
  }

  @Test("What somebody does stands behind their name, and is no other one")
  func jobs() async throws {
    for job in ["Senior Buyer", "Head Gardener", "Property Manager", "Social Services"] {
      #expect(try await Self.found(["Nora Ellis, \(job)"]) == ["Nora Ellis"], "\(job)")
      #expect(try await Self.found(["Nora Ellis", job]) == ["Nora Ellis"], "\(job)")
    }
  }

  // MARK: Where somebody has paid

  private static let statement = [
    "Checking account 5538 2017 4461", "", "Date\tDescription\tAmount\tBalance",
    "Sep 1\tQuillway 22190\t-31.49\t3,088.95",
    "Sep 3\tStreamery.com\t-10.03\t4,244.68", "Sep 3\tFerndale Gas\t-68.17\t4,176.51",
    "Sep 4\tCity Water Dept\t-65.03\t4,111.48", "Sep 5\tPebble Oil 57442\t-75.56\t3,917.03",
    "Sep 9\tBramble #0412\t-43.27\t3,546.94", "Sep 12\tCheck 1041 Alder Lane Apartments LLC\t-890.00\t3,582.01",
    "Sep 20\tZelle to Dana Zelbrod\t-31.24\t3,923.87",
  ]

  @Test("A shop with a number, a web address and a firm called like a street are companies, and begin off")
  func shops() async throws {
    let details = try await LinesOfText([Self.statement]).details()
    #expect(details.filter { $0.kind == .address }.map(\.text) == [])
    #expect(
      details.filter(\.beginsOn).map { "\($0.kind) \($0.text)" } == ["number 5538 2017 4461", "name Dana Zelbrod"])
    let companies = details.filter { $0.kind == .company }.map(\.text)
    for shop in [
      "Quillway 22190", "Streamery.com", "Ferndale Gas", "City Water Dept", "Pebble Oil 57442", "Bramble #0412",
      "Alder Lane Apartments LLC",
    ] {
      #expect(companies.contains(shop), "\(shop) in \(companies)")
    }
  }

  @Test("Whoever lives in such a street is found all the same")
  func homes() async throws {
    for (line, home) in [
      ("Nora Ellis, 1041 Alder Lane, Dayton, OH 45401", "1041 Alder Lane, Dayton, OH 45401"),
      ("Address: 14 Alder Lane Apartments", "14 Alder Lane Apartments"), ("City: Port Ellery", "Port Ellery"),
      ("The cheque went to 12 Alder Lane.", "12 Alder Lane"),
    ] {
      #expect(try await Self.found([line], .address) == [home], "\(line)")
    }
  }
}
