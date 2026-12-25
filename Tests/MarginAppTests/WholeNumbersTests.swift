import CoreGraphics
import Foundation
import MarginCore
import PDFKit
import Testing

@testable import MarginApp

/// Of a row of digits that belongs together nothing stays readable once a part of it is found, whatever it is taken for.
@MainActor
@Suite("Numbers are found as a whole", .serialized)
struct WholeNumbersTests {
  nonisolated static let lines = [
    "SSN on file, card 4417 1234 5678 9113",
    "Steuernummer beantragt, IBAN DE89 3704 0044 0532 0130 00",
    "Social security number: 1 85 05 78 006 084 36",
    "Tax reference 4417 1234 5678 9113",
    "Tax ID 3174 0512 3456 0001",
    "SIN 046 454 286 512 034 771",
    "Nora Ellis 987-65-4321 4471009322581106",
    "SSN 987-65-4321 4471009322581106",
    "SIN 046 454 286 4417123456789113",
    "Kept under 987 65 4321 0123 4567",
    // The same without a word before it, the other way round, and with what stands beside a number in a row of them.
    "Kept on file, card 4417 1234 5678 9113",
    "4471009322581106 987-65-4321",
    "Phone 020 7946 0958 4417 1234 5678 9113",
    "Paid from 4471 0932 8 6620 1187 3",
    "Account 4471 0932 8 987-65-4321",
    "Sort code 60-16-13 account 3192 6819 0042 77",
    "NI number QQ 12 34 56 C 4471 0932 8",
    "Born 9 June 1994, SSN 987 65 4321 4417",
    "DE89 3704 0044 0532 0130 00 4471 0932 8",
    "+44 20 7946 0958 12345 678",
  ]

  @Test("Nothing of a row of digits is left in the copy", arguments: lines)
  func wholeRows(_ line: String) async throws {
    let desk = try CoverDesk(line)
    let model = desk.model
    model.beginHiding()
    try await desk.until("it has looked") { model.hiding?.progress == nil }
    let marked = (model.hiding?.covered ?? []).map(\.place.text)
    model.hideWhatWasFound()
    try await desk.until("it is black") { model.hiding == nil }
    try await desk.settle()
    model.send(aim: .save)
    try await desk.until("the last look") { model.sheet != nil && model.sheet != .lastLook(.working) }
    let copy = try #require(model.copyToSend.flatMap { PDFDocument(data: $0.data)?.string }, "\(line): no copy")
    let open = copy.split(whereSeparator: \.isWhitespace).filter {
      $0.contains(where: \.isNumber) && $0 != "9" && $0 != "1994,"
    }
    #expect(open.isEmpty, "found \(marked), and the copy says: \(copy)")
    model.leaveSheet()
    await desk.close()
  }

  /// How numbers of all kinds are grouped, with a digit for each 0.
  nonisolated static let shapes = [
    "000-00-0000", "000 00 0000", "000 000 000", "0000 0000 0000 0000", "0000000000000000", "00 000 000",
    "0 00 00 00 000 000 00",
    "0000 0000 0000", "00-00-00", "DE00 0000 0000 0000 0000 00", "+00 00 0000 0000", "(000) 000-0000", "000 0000 0000",
    "AB 000000 C", "000-000", "00 000 0000 00", "0000-0000-0000-0000", "000.000.000-00", "0000 000 000", "K0000000",
  ]
  nonisolated static let labels = [
    "", "SSN", "SSN:", "Tax ID", "Tax reference", "Social security number:", "SIN", "Phone", "Tel.", "Account",
    "Account no.:",
    "Card", "Customer number", "Steuernummer", "IBAN", "Passport no.", "Kept under", "Nora Ellis", "Policy",
    "Member ID:",
  ]

  @Test("Two numbers beside each other, whatever they are and whatever stands before them: all of them or none")
  func rowsOfAllKinds() async throws {
    var random = Seeded(20_261_224)
    func number(_ shape: String) -> String {
      String(shape.map { $0 == "0" ? Character(String(Int.random(in: 1...9, using: &random))) : $0 })
    }
    var lines: [String] = []
    for first in Self.shapes {
      for second in Self.shapes {
        let label = Self.labels[lines.count * 7 % Self.labels.count]
        lines.append("They wrote \(label) \(number(first)) \(number(second))".replacing("  ", with: " "))
      }
    }
    let reader = try LinesOfText(lines.map { [$0] })
    let areas = Dictionary(grouping: try await reader.details().flatMap(\.places), by: \.page).mapValues {
      $0.flatMap(\.areas)
    }
    var open: [String] = []
    for (line, page) in zip(lines, reader.pages) {
      let words = try await reader.words(on: page).filter { $0.text.contains(where: \.isNumber) }
      let left = words.filter { word in !(areas[page.id] ?? []).contains { $0.hidesPart(of: word.area) } }
      if !left.isEmpty, left.count < words.count { open.append("\(line): \(left.map(\.text).joined(separator: " "))") }
    }
    #expect(open.isEmpty, "\(open.count) of \(lines.count): \(open.prefix(40).joined(separator: "\n"))")
  }
}

/// The same row of numbers in every run.
private struct Seeded: RandomNumberGenerator {
  private var state: UInt64
  init(_ seed: UInt64) { state = seed }
  mutating func next() -> UInt64 {
    state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
    return state ^ (state >> 31)
  }
}
