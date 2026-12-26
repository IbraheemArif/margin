import AppKit
import DeskKit
import MarginApp
import MarginCore
import MarginUI

// What somebody does to a long document. What is done to the agreement is in `SiteAgreement.swift`.

extension SitePictures {
  func pick(_ hand: Hand) throws {
    try openGuide(in: hand)
    hand.press("Pick pages")
    hand.settle(1.5)
    try hand.goInto(field: Words.current.picking.numbersHint)
    hand.type("1-3, 7-9")
    hand.press(.enter)
    hand.settle(1)
  }

  func numbers(_ hand: Hand) throws {
    try numberPages(in: hand)
    hand.desk.setZoom(1.4)
    // The foot of a page that ends early, and the beginning of the first part.
    hand.show(6, at: 792, 430)
  }

  /// The number alone at the foot of its page, close enough for a phone.
  func numbersFromClose(_ hand: Hand) throws {
    try numberPages(in: hand)
    hand.desk.setZoom(1.65)
    hand.show(6, at: 792, 730)
  }

  private func numberPages(in hand: Hand) throws {
    try openGuide(in: hand)
    hand.press("Numbers")
    hand.settle(1)
    let name = Words.current.labels.formats(.pageOfAll, hand.model.packet.pages.count)
    guard hand.press(name) else { throw Problem.notThere(name) }
    hand.settle(1)
    // As high as what is printed at the foot of these pages, in the measure of this Mac. That is one of the choices that
    // stay out of the way.
    let more = Words.current.labels.more
    guard hand.press(more) else { throw Problem.notThere(more) }
    hand.settle(0.6)
    try hand.replace([("12.7", "9.9"), ("0.50", "0.39"), ("20.3", "9.9"), ("0.80", "0.39")])
    hand.press(more)
    hand.settle(0.6)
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
