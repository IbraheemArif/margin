import CoreGraphics
import Foundation
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

/// The list of private details stays with its ticks as long as the pages it looked through are as they were.
@MainActor
@Suite("Changes while the list of private details is open", .serialized)
struct HidingStaysTests {
  private static let lines = [
    ["Write to nora.ellis@example.com today"], ["and to olive@example.org as well"], ["The heating was mended"],
  ]

  /// Four pages without the last, looked through, and the first place unticked.
  private func open(_ reader: (any PageReading)? = nil, black: Bool = false) async throws -> (CoverDesk, Page.ID) {
    let data = try HiddenDesk.pdf(Self.lines + [["Nobody sends this page"]])
    let desk = try CoverDesk(data, reader: reader)
    let (model, last) = (desk.model, desk.page(3).id)
    if black { model.blackOut([Cover(area: CGRect(x: 60, y: 600, width: 200, height: 120))], on: last) }
    model.holdBack([last])
    model.beginHiding()
    try await desk.until("the list") { model.hiding?.choice != nil }
    model.toggleHiding(at: 0)
    #expect(model.hiding?.covered.count == 1)
    return (desk, last)
  }

  private func expectStays(_ model: DocumentModel, _ what: String) {
    #expect(model.hiding?.isCovered(0) == false && model.hiding?.covered.count == 1, "\(what)")
    #expect(model.message?.title != Words.current.hiding.outdated, "\(what)")
  }

  @Test("Deleting a page that is left out of the copy, and undoing that, leaves the list as it is")
  func deletingALeftOutPage() async throws {
    let (desk, last) = try await open()
    desk.model.delete(pages: [last])
    #expect(desk.model.heldPages.isEmpty)
    expectStays(desk.model, "after deleting it")
    desk.model.undo()
    #expect(desk.model.heldPages.map(\.id) == [last])
    expectStays(desk.model, "after Undo")
    await desk.close()
  }

  @Test("What is read under black on a page that is left out leaves the list as it is")
  func readingALeftOutPage() async throws {
    let gate = SlowReader.Gate()
    gate.close(3)
    let (desk, _) = try await open(SlowReader(gate), black: true)
    gate.open()
    try await desk.until("it is read") { desk.model.unread.isEmpty }
    expectStays(desk.model, "after reading it")
    await desk.close()
  }

  @Test("A page that comes into the copy, leaves it or is turned makes the places wrong, and closes the list")
  func changesThatCount() async throws {
    let changes: [(String, @MainActor (DocumentModel, Page.ID) -> Void)] = [
      ("put back", { $0.putBack($1) }),
      ("another one left out", { model, _ in model.holdBack([model.packet.pages[2].id]) }),
      ("deleted", { model, _ in model.delete(pages: [model.packet.pages[2].id]) }),
      ("turned", { model, _ in model.turnPages([model.packet.pages[0].id]) }),
      (
        "one for another",
        { model, last in
          model.change { packet in
            try packet.takeOut([packet.pages[2].id])
            packet.putBack(last, at: 0)
          }
        }
      ),
    ]
    for (what, change) in changes {
      let (desk, last) = try await open()
      change(desk.model, last)
      #expect(desk.model.hiding == nil, "\(what)")
      #expect(desk.model.message?.title == Words.current.hiding.outdated, "\(what)")
      await desk.close()
    }
  }
}
