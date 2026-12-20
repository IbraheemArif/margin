import CoreGraphics
import DeskKit
import Foundation
import MarginCore
import MarginUI
import PDFKit
import Testing

@testable import MarginApp

/// What was blacked out and then cut off, in the window.
extension WindowTests {
  /// Cuts everything off page 1 but a part of it, measured from the top as it is seen.
  private func crop(_ desk: Desk, to area: CGRect) {
    let page = desk.pages[0]
    let frame = CGRect(x: area.minX, y: page.size.height - area.maxY, width: area.width, height: area.height)
    desk.model.cropping = CropFrame(page: page.id, box: .box(frame))
    desk.model.crop(isEverywhere: false)
  }

  private func lastLook(_ desk: Desk) throws -> CheckedCopy {
    desk.hand.command("s")
    #expect(desk.hand.wait(40) { desk.model.sheet != .lastLook(.working) })
    return try #require(desk.model.copyToSend)
  }

  @Test("What was blacked out, cropped away and shown again is still black, and not in the copy")
  func blackComesBackAfterACrop() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      desk.hand.drag(from: desk.hand.onPage(0, 75, 675), to: desk.hand.onPage(0, 200, 675))
      #expect(desk.marks().first?.blackout?.text == "Passport 5550104728")
      let id = desk.marks()[0].id
      crop(desk, to: CGRect(x: 40, y: 250, width: 530, height: 200))
      #expect(desk.pages[0].isTrimmed && desk.marks().isEmpty && desk.model.heldDetailCount == 0)
      #expect(!desk.desk.margin.notes.contains { $0.kind == .heldDetail }, "nobody sees it there")
      #expect(desk.model.hasWork && desk.model.packet.savedWork.version == 4)
      desk.model.showWhole([desk.pages[0].id])
      #expect(desk.marks().map(\.id) == [id])
      #expect(desk.hand.wait { desk.desk.margin.notes.contains { $0.detail == "Passport 5550104728" } })
      let copy = try lastLook(desk)
      #expect(copy.report.blackAreas == 1 && copy.report.alsoWritten.isEmpty)
      #expect(copy.data.range(of: Data("5550104728".utf8)) == nil)
      let text = try #require(PDFDocument(data: copy.data)?.string)
      #expect(!text.contains("5550104728") && !text.contains("Passport") && text.contains("Born"), "\(text)")
    }
  }

  @Test("A name that was cropped away with its black is still looked for, and still offered")
  func cutOffNamesAreStillHeld() async throws {
    try await Desk.work(.agreement) { desk in
      desk.take("b")
      desk.hand.drag(from: desk.hand.onPage(0, 183, 526), to: desk.hand.onPage(0, 212, 526))
      let offer = "The same is written on page 2."
      #expect(desk.hand.wait { desk.model.message?.title == offer })
      crop(desk, to: CGRect(x: 40, y: 250, width: 530, height: 200))
      #expect(desk.model.isSaid(SameElsewhere.id), "the name on page 2 is as much of a secret as before")
      let copy = try lastLook(desk)
      #expect(copy.report.alsoWritten.map(\.page) == [2] && copy.report.blackAreas == 0)
      desk.model.leaveSheet()
      #expect(desk.model.message?.title == offer)
      desk.model.messages.endShown(.action)
      #expect(desk.marks(1).first?.blackout?.text == "Nora Ellis")
    }
  }
}
