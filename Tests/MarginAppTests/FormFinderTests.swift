import DeskKit
import Foundation
import MarginCore
import Testing

@testable import MarginApp

/// The blanks the way the app finds them, from what is printed.
@Suite struct FormFinderTests {
  private func page(_ paper: Data) throws -> Page {
    let file = try SourceFile(contents: paper, from: URL(filePath: "/nowhere/Paper.pdf"))
    return Packet(file).pages[0]
  }

  @Test("A form is known as one, and its blanks have the names that are printed beside them")
  func form() async throws {
    let page = try page(Papers.form())
    let found = try await FormFinder().read(page, isAsked: false)
    #expect(found.isClearlyForm)
    let counted = found.blanks.filter { !$0.isOptional }
    for name in ["Your name", "Phone", "Address", "City", "Postcode"] {
      #expect(counted.contains { $0.name == name }, "\(name) in \(found.blanks.map(\.name))")
    }
    // The same blanks have the same names the next time, or answers would lose their place.
    let again = try await FormFinder().read(page, isAsked: true)
    #expect(again.blanks.map(\.id) == found.blanks.map(\.id) && Set(found.blanks.map(\.id)).count == found.blanks.count)
  }

  @Test("A statement is no form, and someone can still write where they click")
  func statement() async throws {
    let page = try page(Papers.statement())
    #expect(try await FormFinder().read(page, isAsked: false).isClearlyForm == false)
    #expect(try await FormFinder().blank(at: CGPoint(x: 180, y: 352), on: page) != nil)
  }

  @Test("What is written stands over the line and inside the blank")
  func placing() async throws {
    let page = try page(Papers.form())
    for blank in try await FormFinder().read(page, isAsked: true).blanks where blank.kind == .line {
      let placed = AnswerSetting.placement(of: "Nora Ellis", in: blank, on: page)
      guard case .letters(let runs, let size, _) = placed.place else {
        #expect(Bool(false), "nothing was placed in \(blank.name)")
        continue
      }
      #expect(size >= 7 && runs.allSatisfy { blank.area.insetBy(dx: -1, dy: -3).contains($0.origin) })
    }
  }
}
