import Foundation
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

/// *ELLIS/NORA MAE MRS*: if one side of the slash is somebody, all of it is, and *TENANT/OWNER* is nobody.
@Suite("Names as tickets, bookings and passenger lists write them")
struct NamesOnTicketsTests {
  private static func places(_ lines: [String]) async throws -> [FoundPlace] {
    try await LinesOfText([lines]).details().filter { $0.kind == .name }.flatMap(\.places)
  }

  /// The places that have a part of the name.
  private static func places(of name: String, in lines: [String]) async throws -> [FoundPlace] {
    let words = name.split { " /".contains($0) }.filter { $0.count > 2 && $0 != "MRS" }
    return try await places(lines).filter { place in words.contains { place.text.contains($0) } }
  }

  /// Said by themselves they are somebody because of the first name, the title, or two names without a space.
  private static let names = [
    "ELLIS/NORA", "ELLIS/NORA MAE MRS", "ELLIS/NORA MAE", "HART/NORA QVARNIA", "HART/OLIVEROSE", "STONE/PEDERLARS MR",
    "QVARN/MAY MS", "ZELBROD/AUGUST MR",
    "BELL/SUMMER MISS", "VAN DER MEER/ANNA", "ELLIS-HART/NORA MS", "PENN/T J MR", "MASON/ROSA MRS", "WOOD/HOPE MSTR",
  ]

  @Test("All of the name goes as one place in one line, with what is before and behind the slash", arguments: names)
  func whole(_ name: String) async throws {
    for lines in [
      ["Please keep this paper with you at all times and show it at the gate.", "", name],
      ["Please keep this paper with you at all times. It is for \(name), and for nobody else."],
      ["BOOKING REFERENCE QX7T4M", "PASSENGER", name, "SEAT 14A"],
      ["No\tPassenger\tSeat", "1\tTOM SOLHAUG\t14A", "2\t\(name)\t14B", "3\tRAO/ANANYA MRS\t14C"],
      ["ETKT 000 2400417733 \(name) SEAT 14A"],
    ] {
      let places = try await Self.places(of: name, in: lines)
      #expect(places.map(\.text) == [name], "\(lines)")
      #expect(places.first?.areas.count == 1 && places.first?.lines.isEmpty == true, "\(lines)")
    }
  }

  @Test(
    "It is enough that one side is somebody elsewhere",
    arguments: [
      ("QVARN/APRIL", "Dear Ms Qvarn,"), ("QVARN/BABY", "Dear Ms Qvarn,"), ("WOOD/PAGE", "Dear Mr Peder Wood,"),
      ("HART/BRANCH MAE", "Dear Ms Hart,"), ("HART/BRANCH", "Dear Ms Olive Hart,"),
      ("FIELD/OTTILIE", "Ottilie Zelbrod signs for all of them."),
    ])
  func elsewhere(_ name: String, _ line: String) async throws {
    let reader = try LinesOfText([
      [line, "", "Thank you for your booking with us. This is what we have for you."], ["\(name)   14A"],
    ])
    let there = try await reader.details().filter { $0.kind == .name }.flatMap(\.places)
      .filter { $0.page == reader.pages[1].id }
    #expect(there.map(\.text) == [name] && there.first?.areas.count == 1, "\(there.map(\.text))")
  }

  @Test("A word that only somebody's first name is like stays a word")
  func wordsLikeFirstNames() async throws {
    let lines = ["Dear Mr Will Carter,", "", "Please read the WILL/TRUST and the BILL/INVOICE."]
    #expect(try await Self.places(lines).map(\.text) == ["Mr Will Carter"])
  }

  @Test("Two of one family are two, and each has only the own place")
  func family() async throws {
    let reader = try LinesOfText([["PASSENGERS", "ZELBROD/PEDER MR", "ZELBROD/JUNE MRS"]])
    let people = try await reader.details().filter { $0.kind == .name }
    #expect(people.map { $0.places.map(\.text) } == [["ZELBROD/PEDER MR"], ["ZELBROD/JUNE MRS"]])
  }

  @Test(
    "Two words with a slash between them are nobody",
    arguments: [
      "and/or", "AND/OR", "Mr/Mrs", "MR/MRS", "Tenant/Owner", "TENANT/OWNER", "km/h", "KM/H", "YES/NO", "CT/MRI",
      "PC/ABS", "INPUT/OUTPUT", "MAY/JUNE", "SPRING/SUMMER", "FATHER/MOTHER", "Ellis/Hart household",
    ])
  func things(_ thing: String) async throws {
    for line in [thing, "Please say here which of them it is: \(thing) as far as you know."] {
      let found = try await Self.places([line, "", "Please keep this paper with you at all times."])
      #expect(found.isEmpty, "\(line): \(found.map(\.text))")
    }
    // Beside somebody with one of the names nothing changes for them either.
    let found = try await Self.places(["Dear Ms Nora Ellis,", "", "The \(thing) is meant here."]).map(\.text)
    #expect(!found.contains { $0.contains("household") || $0 == thing }, "\(found)")
  }
}
