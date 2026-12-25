import AppKit
import DeskKit
import MarginCore
import MarginUI
import Testing

@testable import MarginApp

extension WindowTests {
  /// A letter with a large heading beside a name in small print, and a second page that says some of it once more.
  private static func letter() throws -> Data {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    let consumer = try #require(CGDataConsumer(data: data))
    let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
    func page(_ lines: [(String, CGFloat, CGFloat, CGFloat)]) {
      context.beginPDFPage(nil)
      for (text, size, x, y) in lines {
        let font = NSFont(name: "Helvetica", size: size) ?? .systemFont(ofSize: size)
        context.textPosition = CGPoint(x: x, y: y)
        CTLineDraw(
          CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font])), context)
      }
      context.endPDFPage()
    }
    page([
      ("we wrote to several of the others", 9, 72, 712), ("Witness: Rupert Zelbrodinskaya", 9, 72, 700),
      ("Garden", 48, 300, 700),
      ("Tenant: Ottilie Qvarn", 12, 72, 670), ("12 High Street, Hexham NE46 9ZZ", 12, 72, 640),
      ("Second home: 12 2nd Street, Hexham NE46 9ZZ", 12, 72, 610), ("Policy number: PA 7731 0052", 12, 72, 580),
      ("Date of birth: 9 June 1994", 12, 72, 550),
    ])
    page([
      ("The bins of 12 High Street are out, says Ms Qvarn.", 12, 72, 700), ("She was born on 09/06/1994.", 12, 72, 670),
      ("Ref 77310052 is closed.", 12, 72, 640), ("Rupert Zelbrodinskaya was there as well.", 12, 72, 610),
    ])
    context.closePDF()
    return data as Data
  }

  @Test("What Find private covers is looked for like everything else that was covered, and streets are as well")
  func theLastLookGoesOn() async throws {
    try await Desk.onRunLoop {
      let file = FileManager.default.temporaryDirectory.appending(path: "covered-\(UUID().uuidString).pdf")
      try Self.letter().write(to: file)
      defer { try? FileManager.default.removeItem(at: file) }
      let hand = Hand(engines: .real(Keeper(WorkInMemory())))
      defer { hand.close() }
      try #require(hand.open(file))
      let model = hand.model
      @MainActor func look() -> CheckedCopy? {
        model.send(aim: .save)
        #expect(hand.wait(30) { model.sheet != .lastLook(.working) && model.sheet != nil })
        defer { model.leaveSheet() }
        return model.copyToSend
      }
      @MainActor func findPrivate() {
        model.beginHiding()
        #expect(hand.wait(20) { model.hiding?.progress == nil })
      }
      // All of it goes, also the name beside the heading, and then nothing is left to say.
      findPrivate()
      model.hideWhatWasFound()
      let all = try #require(look(), "the copy was stopped: \(String(describing: model.sheet))")
      #expect(all.stillSays.isEmpty, "\(all.stillSays)")
      model.undo()
      // Whoever leaves the second page as it is hears of each thing that it still says.
      findPrivate()
      let found = try #require(model.hiding).found
      let second = model.packet.pages[1].id
      for (index, place) in found.enumerated() where place.place.page == second && place.beginsOn {
        model.toggleHiding(at: index)
      }
      model.hideWhatWasFound()
      // The black beside the heading lies on the name, or this copy would be stopped.
      let some = try #require(look(), "the copy was stopped")
      let said = some.stillSays.filter { $0.page == 2 }.map(\.text).joined(separator: " | ")
      for wanted in ["Qvarn", "12 High Street", "7731", "1994", "Zelbrodinskaya"] {
        #expect(said.contains(wanted), "\(wanted): \(said)")
      }
    }
  }
}
