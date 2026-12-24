import AppKit
import DeskKit
import MarginApp
import MarginCore
import MarginUI

// What somebody does in each picture of the window.

extension SitePictures {
  /// Somebody reads the lease they were sent, which is filled in, and has a question about it.
  ///
  /// The end of the term is right under the toolbar, and the question close below it, where it is seen on a small screen.
  func markLease(_ hand: Hand, zoom: Double) throws {
    try open(filledLease(), in: hand)
    hand.waveAway { _ in true }
    hand.desk.setZoom(zoom)
    hand.scroll(0, across: -2000)
    hand.show(0, at: 508, hand.underBar)
    hand.model.pickUp(.draw)
    hand.drag(
      Writing.roughCircle(in: CGRect(x: 178.5, y: 590, width: 75, height: 27)).map { hand.onPage(0, $0.x, $0.y) })
    hand.model.pickUp(.highlight)
    hand.drag(from: hand.onPage(0, 98, 670), to: hand.onPage(0, 198, 670))
    hand.model.pickUp(.note)
    hand.click(hand.onPage(0, 150, 670))
    hand.settle(0.4)
    hand.type("Renews by itself? Ask Edith.")
    hand.press(.escape)
    hand.settle(0.3)
    hand.model.pickUp(.highlight)
    // That notes stay on this Mac is said once, and goes by itself.
    hand.settle(9)
  }

  func fillIn(_ hand: Hand) throws {
    try openForm(in: hand)
    hand.desk.setZoom(1.5)
    hand.show(0, at: 36, 176)
    hand.model.goThrough()
    hand.settle(1)
    hand.show(0, at: 36, 176)
  }

  func fillInNarrow(_ hand: Hand) throws {
    try openForm(in: hand)
    hand.desk.setZoom(1.7)
    hand.model.goThrough()
    hand.settle(1)
    hand.scroll(0, across: -2000)
    hand.show(0, at: 292, 520)
  }

  func getReadyToSign(_ hand: Hand) throws {
    try openFormToSign(in: hand)
    hand.desk.setZoom(1.6)
    hand.show(0, at: 588, 612)
    hand.type("s")
  }

  func sign(_ hand: Hand) throws {
    try signForm(in: hand)
    hand.type("s")
  }

  /// The date is the last thing on the form, right after the name.
  func date(_ hand: Hand) throws {
    try openFormToSign(isDated: false, in: hand)
    hand.desk.setZoom(1.6)
    hand.show(0, at: 588, 612)
    try signForm(in: hand)
    hand.model.pickUp(.date)
    hand.click(hand.onPage(0, 490, 593))
    hand.settle(0.5)
    hand.model.pickUp(.date)
  }

  func yours(_ hand: Hand) throws {
    try openForm(in: hand)
    hand.press("Yours")
    hand.settle(0.6)
    hand.show(0, at: 0, hand.underBar + 24)
    hand.click(hand.onPage(0, 200, 292))
    hand.settle(1)
  }

  func edit(_ hand: Hand) throws {
    try openLease(in: hand)
    hand.waveAway { _ in true }
    hand.desk.setZoom(1.34)
    hand.show(0, at: 0, hand.underBar + 24)
    hand.type("e")
    hand.click(hand.onPage(0, 300, 110))
    hand.command("a")
    hand.type("Lease for 14 Alder Lane, Apartment 3")
    // What is new stands out: the address, back to its first word.
    for _ in 0..<5 { hand.press(.left, flags: [.option, .shift]) }
  }

  /// A copy of the first page, as somebody else would get it: what was typed there is printed now.
  func findPrivate(_ hand: Hand) throws {
    let page = files.folder.appending(path: Paper.lease.rawValue + ".pdf")
    let writer = sit()
    try openLease(
      landlord: "Edith Whitlock", tenant: "Nora Ellis, 555-0104, nora.ellis@example.com",
      address: "14 Alder Lane, Apartment 3, Port Ellery", project: "", in: writer.hand)
    writer.hand.model.delete(pages: writer.hand.model.packet.pages.dropFirst().map(\.id))
    try save(writer.hand, to: page)
    writer.quit()

    try open(page, in: hand)
    hand.waveAway { _ in true }
    hand.press("Find private")
    guard hand.wait(30, until: { hand.frame(of: "Cancel") != nil }) else { throw Problem.notThere("Cancel") }
    hand.settle(1)
    // The number of the form and the address of the office aren't private, so she leaves them.
    hand.click(hand.onPage(0, 516, 40))
    hand.click(hand.onPage(0, 220, 171))
    hand.settle(0.5)
  }

  func blackOut(_ hand: Hand, zoom: Double) throws {
    try openStatement(in: hand)
    // Beside a paper that asks for nothing it is closed until somebody opens it.
    if !hand.model.marginIsOpen { hand.choose("Show Margin") }
    hand.settle(0.5)
    hand.desk.setZoom(zoom)
    hand.scroll(0, across: -2000)
    hand.show(0, at: 0, hand.underBar + 24)
    blackOutAccount(in: hand)
  }

  func pick(_ hand: Hand) throws {
    try openGuide(in: hand)
    hand.press("Pick pages")
    hand.settle(1.5)
    try hand.goInto(field: "1-3, 7-9")
    hand.type("1-3, 7-9")
    hand.press(.enter)
    hand.settle(1)
  }

  func numbers(_ hand: Hand) throws {
    try openGuide(in: hand)
    var choices = LabelChoices(.numbers)
    choices.choose(.pageOfAll)
    // As high as what is printed at the foot of these pages.
    choices.distance = 28
    Settled.setLabels(choices)
    hand.press("Numbers")
    hand.settle(1)
    hand.desk.setZoom(1.4)
    // The foot of one page and the beginning of the next.
    hand.show(2, at: 792, 590)
  }

  func watermark(_ hand: Hand) throws {
    try openLease(in: hand)
    hand.waveAway { _ in true }
    var choices = LabelChoices(.watermark)
    choices.words = "DEMO"
    Settled.setLabels(choices)
    hand.press("Watermark")
    hand.settle(1)
    hand.choose("Fit the Page")
    hand.settle(0.5)
  }

  /// The tax guide, with a line marked far down in it, where no picture shows it: there is something to save.
  private func openGuide(in hand: Hand) throws {
    try open(titled(.guide), isForm: false, in: hand)
    hand.show(60, at: 300, 400)
    hand.wait { !hand.desk.wordsAreMissing }
    hand.type("h")
    hand.drag(from: hand.onPage(60, 60, 300), to: hand.onPage(60, 150, 300))
    hand.press(.escape)
    hand.press(.escape)
    hand.show(0, at: 0, hand.underBar + 24)
  }
}
