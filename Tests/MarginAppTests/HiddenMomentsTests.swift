import CoreGraphics
import Foundation
import MarginUI
import PDFKit
import Testing

@testable import MarginApp
@testable import MarginCore

/// What is blacked out, moved or read while something else is being made.
extension HiddenTests {
  private static let lease = [
    ["Let to Nora Ellis from May", "Passport 5550104728 was shown"],
    ["The passport 5550104728 is known", "On the first of the month"], ["Nothing else is written here"],
  ]

  private func cover(_ text: String, on index: Int = 0, of desk: CoverDesk) async throws {
    let words = try await desk.words(index)
    let parts = text.split(separator: " ").map(String.init)
    let area = words.filter { parts.contains($0.text) }.reduce(CGRect.null) { $0.union($1.area) }
    #expect(!area.isNull)
    desk.model.blackOut([Cover(area: area.insetBy(dx: -1, dy: -1))], on: desk.page(index).id)
  }

  private func files(in place: URL) throws -> [Data] {
    try ((try? FileManager.default.contentsOfDirectory(at: place, includingPropertiesForKeys: nil)) ?? [])
      .map { try Data(contentsOf: $0) }
  }

  @Test(
    "What is blacked out or taken out while a document is being split is in none of the files",
    arguments: [true, false])
  func changedWhileSplitting(_ isBlack: Bool) async throws {
    let desk = try CoverDesk(
      HiddenDesk.pdf((1...30).map { $0 == 25 ? ["Let to Nora Ellis from May"] : ["Page \($0) says nothing"] }))
    let (model, place) = (desk.model, desk.folder.appending(path: "Parts"))
    model.split(.every(1), to: place)
    try await desk.until("the third file") { model.message?.title.contains("file 3 of") == true }
    if isBlack { try await cover("Nora Ellis", on: 24, of: desk) } else { model.holdBack([desk.page(24).id]) }
    try await desk.until("the files") { model.splitting == nil }
    let files = try files(in: place)
    #expect(files.count == (isBlack ? 30 : 29), "\(model.message?.title ?? "")")
    #expect(!files.contains { Outcome(copies: [$0]).says("Nora Ellis") })
    await desk.close()
  }
}
