import AppKit
import DeskKit
import MarginApp
import MarginCore
import MarginUI
import PDFKit

// One paper for almost every picture of the window: the rental agreement that the website shows from very close in its
// opening. Each tool does one thing to it. The paper doesn't move meanwhile, so that whoever presses one tool after the
// other sees somebody at work on one page.

extension SitePictures {
  /// Where the marks of the opening are on the first page, from its top left.
  private enum Front {
    /// *Monday, 1 March 2027*, circled once and a little past where the pen began. The website draws the same ring.
    static let ring: [CGPoint] = {
      let turns: [[(CGFloat, CGFloat)]] = [
        [(190, 376), (214, 366), (296, 364), (324, 375)], [(324, 375), (350, 388), (318, 402), (254, 403)],
        [(254, 403), (196, 404), (162, 394), (176, 381)], [(176, 381), (184, 374), (206, 370), (226, 369)],
      ]
      return turns.flatMap(bent)
    }()
    /// An arrow from the note to the ring, as far as the paper goes, and its two barbs.
    static let arrow = [
      bent([(572, 397), (500, 403), (420, 402), (358, 389)]), bent([(358, 389), (361, 392), (364, 396), (368, 399)]),
      bent([(358, 389), (363, 388), (368, 386), (373, 385)]),
    ]

    /// Places along a line that is drawn towards two others on its way.
    private static func bent(_ turn: [(CGFloat, CGFloat)]) -> [CGPoint] {
      (0...24).map { step in
        let t = CGFloat(step) / 24
        let shares = [pow(1 - t, 3), 3 * pow(1 - t, 2) * t, 3 * (1 - t) * t * t, t * t * t]
        return zip(turn, shares).reduce(.zero) { CGPoint(x: $0.x + $1.0.0 * $1.1, y: $0.y + $1.0.1 * $1.1) }
      }
    }
    static let rent = (from: CGPoint(x: 185, y: 446), to: CGPoint(x: 314, y: 446))
    static let passport = (from: CGPoint(x: 75, y: 675), to: CGPoint(x: 195, y: 675))
    static let birthday = (from: CGPoint(x: 240, y: 675), to: CGPoint(x: 330, y: 675))
  }

  // MARK: The paper on the desk

  /// The first page from its heading to the identification. For a phone, whose window is higher, all that is printed on it.
  func layFront(_ hand: Hand) {
    lay(0, top: hand.window.frame.height > Self.window.height ? 77 : 243, zoom: 1.5, in: hand)
  }

  /// The second page, close to where both of them sign.
  func layBack(_ hand: Hand) { lay(1, left: 40, top: 400, zoom: 1.9, in: hand) }

  /// Lays a page so that this place of it is at the top left of what can be seen, and to the same pixel each time.
  func lay(_ page: Int, left: CGFloat? = nil, top: CGFloat, zoom: Double, in hand: Hand) {
    hand.desk.setZoom(zoom)
    hand.settle(0.3)
    hand.scroll(-20_000, across: -4_000)
    hand.settle(0.3)
    let corner = hand.onPage(page, left ?? 0, top)
    hand.scroll(corner.y - hand.underBar, across: left == nil ? 0 : corner.x - PagesSize.usual.strip)
    hand.waitUntilSharp()
  }

  // MARK: What Nora has done to it

  /// Opens the agreement and does to it what the opening shows.
  func openAgreement(isSigned: Bool = true, isBlack: Bool = true, in hand: Hand) throws {
    let file = try place(for: "Rental agreement")
    try Papers.agreement().write(to: file)
    try open(file, isForm: false, in: hand)
    hand.wait { !hand.desk.wordsAreMissing }
    if !hand.model.marginIsOpen { hand.choose("Show Margin") }
    if isSigned { try signAgreement(in: hand) }
    layFront(hand)
    func draw(_ way: (from: CGPoint, to: CGPoint)) {
      hand.drag(from: hand.onPage(0, way.from.x, way.from.y), to: hand.onPage(0, way.to.x, way.to.y))
      hand.settle(0.4)
    }
    hand.model.pickUp(.draw)
    hand.drag(Front.ring.map { hand.onPage(0, $0.x, $0.y) })
    hand.model.pickUp(.highlight)
    draw(Front.rent)
    if isBlack {
      hand.model.pickUp(.blackOut)
      draw(Front.passport)
    }
    hand.model.pickUp(.note)
    hand.click(hand.onPage(0, 460, 388))
    hand.settle(0.4)
    hand.type("Keys at 9?")
    hand.press(.escape)
    hand.settle(0.3)
    hand.model.pickUp(.select)
    layFront(hand)
  }

  /// Her name on the line of the tenant, written as large as the line has room for.
  func signAgreement(in hand: Hand) throws {
    layBack(hand)
    hand.model.pickUp(.sign)
    // The line is looked for once Sign is in hand.
    hand.wait(20) { !hand.model.placesToSign.isEmpty }
    hand.settle(1)
    // On a Mac that is busy with other things a click can come too early.
    for _ in 0..<3 where Self.signature(on: 1, in: hand) == nil {
      hand.click(hand.onPage(1, 440, 622))
      hand.wait(3) { Self.signature(on: 1, in: hand) != nil }
    }
    hand.settle(0.6)
    guard let first = Self.signature(on: 1, in: hand)?.frame else { throw Problem.notThere("signature") }
    // By its corner, whose dot lies just outside of it, and then to where a hand would begin.
    let (width, room) = (176.0, 2.4)
    let height = first.height * width / first.width
    let corner = CGPoint(x: first.maxX + room, y: 792 - first.maxY - room)
    hand.drag(
      from: hand.onPage(1, corner.x, corner.y),
      to: hand.onPage(1, corner.x + width - first.width, corner.y - height + first.height))
    hand.settle(0.4)
    guard let grown = Self.signature(on: 1, in: hand)?.frame, abs(grown.width - width) < 8 else {
      throw Problem.notMade("signature")
    }
    // Its foot stood a little under the line, and is as much larger now.
    let foot = (632 - (792 - first.minY)) * -(grown.height / first.height - 1)
    let (from, across) = (CGPoint(x: grown.midX, y: 792 - grown.midY), 371 - grown.minX)
    hand.drag(from: hand.onPage(1, from.x, from.y), to: hand.onPage(1, from.x + across, from.y + foot))
    hand.press(.escape)
    hand.settle(0.3)
  }

  // MARK: One tool after the other

  func highlight(_ hand: Hand) throws {
    try openAgreement(in: hand)
    hand.model.pickUp(.highlight)
  }

  /// A second note, while it is being written.
  func note(_ hand: Hand) throws {
    try openAgreement(in: hand)
    writeNote(in: hand)
    layFront(hand)
  }

  private func writeNote(in hand: Hand) {
    hand.model.pickUp(.note)
    hand.click(hand.onPage(0, 460, 476))
    hand.settle(0.4)
    hand.type("Room for the bicycle?")
  }

  /// The upper half of the page, and the note right beside it. The margin has no button here, because she hasn't come to
  /// the line to sign yet.
  func noteFromClose(_ hand: Hand) throws {
    try openAgreement(isSigned: false, in: hand)
    writeNote(in: hand)
    lay(0, left: 40, top: -20, zoom: 2.235, in: hand)
  }

  /// An arrow from the note to the ring.
  func drawArrow(_ hand: Hand) throws {
    try openAgreement(in: hand)
    hand.model.pickUp(.draw)
    for line in Front.arrow { hand.drag(line.map { hand.onPage(0, $0.x, $0.y) }) }
    layFront(hand)
  }

  /// Something that was drawn, picked up by its line.
  func pickRing(_ hand: Hand) throws {
    try openAgreement(in: hand)
    hand.click(hand.onPage(0, Front.ring[0].x, Front.ring[0].y))
    layFront(hand)
  }

  func addText(_ hand: Hand) throws {
    try openAgreement(in: hand)
    hand.model.pickUp(.text)
    hand.click(hand.onPage(0, 366, 473.4))
    hand.type("Bicycle in the storage room")
    enlarge(by: 4, in: hand)
    layFront(hand)
  }

  func box(_ hand: Hand) throws {
    try openAgreement(in: hand)
    hand.model.choose(.box)
    hand.drag(from: hand.onPage(0, 176, 464), to: hand.onPage(0, 338, 487))
    layFront(hand)
  }

  func stamp(_ hand: Hand) throws {
    try openAgreement(in: hand)
    hand.model.pickUp(.stamp)
    hand.click(hand.onPage(0, 400, 446))
    hand.settle(0.4)
    hand.press(.escape)
    hand.model.pickUp(.stamp)
    layFront(hand)
  }

  /// Covers a line with the colour of the paper and writes another one there, which looks like what was printed.
  func whiteOut(_ hand: Hand) throws {
    try openAgreement(in: hand)
    hand.model.pickUp(.whiteOut)
    hand.drag(from: hand.onPage(0, 178, 464), to: hand.onPage(0, 372, 488))
    hand.settle(0.4)
    hand.model.pickUp(.text)
    hand.click(hand.onPage(0, 182, 475.5))
    hand.type("One storage room, two cats")
    hand.press(.escape)
    hand.press(.escape)
    hand.model.pickUp(.whiteOut)
    layFront(hand)
  }

  /// The heading, because it is seen at once, and because it has its line for itself: of a row, *Edit text* takes the name
  /// and the fact as one line.
  func edit(_ hand: Hand) throws {
    try openAgreement(in: hand)
    hand.model.pickUp(.editText)
    hand.click(hand.onPage(0, 120, 298))
    hand.settle(0.3)
    hand.command("a")
    hand.type("Lease agreement")
    // What is new stands out: the first word.
    for _ in 0..<2 { hand.press(.left, flags: .option) }
    hand.press(.right, flags: [.option, .shift])
    layFront(hand)
  }

  /// A new text beside large print is as large as the usual print of the page. This makes it as large as the row.
  private func enlarge(by steps: Int, in hand: Hand) {
    // The plus right of the size, which has no name for VoiceOver.
    for _ in 0..<steps {
      hand.click(CGPoint(x: 351, y: 134))
      hand.settle(NSEvent.doubleClickInterval * 1.1)
    }
    hand.settle(0.3)
  }

  func blackOut(_ hand: Hand) throws {
    try openAgreement(in: hand)
    hand.model.pickUp(.blackOut)
    hand.drag(
      from: hand.onPage(0, Front.birthday.from.x, Front.birthday.from.y),
      to: hand.onPage(0, Front.birthday.to.x, Front.birthday.to.y))
    hand.settle(0.6)
    layFront(hand)
  }

  func findPrivate(_ hand: Hand) throws {
    try openAgreement(isBlack: false, in: hand)
    hand.press("Find private")
    guard hand.wait(30, until: { hand.frame(of: "Cancel") != nil }) else { throw Problem.notThere("Cancel") }
    hand.settle(1)
    layFront(hand)
  }

  func watermark(_ hand: Hand) throws {
    try openAgreement(in: hand)
    hand.press("Watermark")
    hand.settle(1)
    try hand.replace([("DRAFT", "COPY")])
    // Small enough to be seen whole.
    hand.model.labels?.size = 96
    hand.settle(1)
    layFront(hand)
  }

  /// Her phone number, out of what she has saved, in the row of the home.
  func yours(_ hand: Hand) throws {
    try openAgreement(in: hand)
    hand.press("Yours")
    hand.settle(0.6)
    layFront(hand)
    guard hand.press("Phone, 555-0104") else { throw Problem.notThere("555-0104") }
    hand.click(hand.onPage(0, 372, 357.4))
    hand.settle(0.6)
    enlarge(by: 4, in: hand)
    layFront(hand)
  }

  // MARK: The second page

  func getReadyToSign(_ hand: Hand) throws {
    try openAgreement(isSigned: false, in: hand)
    layBack(hand)
    hand.model.pickUp(.sign)
    hand.settle(1)
  }

  func sign(_ hand: Hand) throws {
    try signAgreement(in: hand)
    hand.model.pickUp(.sign)
    layBack(hand)
  }

  func date(_ hand: Hand) throws {
    try openAgreement(in: hand)
    try dateAgreement(in: hand)
    hand.model.pickUp(.date)
    layBack(hand)
  }

  private func dateAgreement(in hand: Hand) throws {
    layBack(hand)
    hand.model.pickUp(.date)
    hand.click(hand.onPage(1, 485, 644.6))
    hand.settle(0.5)
    hand.press(.escape)
  }

  // MARK: The paper by itself

  /// Both pages as they are in the copy that she sends, without the app and without the page of notes.
  func drawAgreement() throws {
    let sitting = sit()
    let hand = sitting.hand
    try openAgreement(in: hand)
    try dateAgreement(in: hand)
    hand.model.holdBack([hand.model.packet.pages[2].id])
    hand.settle(0.6)
    let copy = files.folder.appending(path: "Agreement.pdf")
    try save(hand, to: copy)
    sitting.quit()
    guard let document = PDFDocument(url: copy), document.pageCount == 2 else { throw Problem.notMade("agreement") }
    for page in 0..<2 {
      let picture = try Self.picture(of: page, in: document, width: 1836)
      try web.write(picture, to: folder.appending(path: "papers/agreement-\(page + 1).webp"), quality: 82)
    }
    print("agreement")
  }

  // MARK: A form

  /// The form of a new vet, with two answers in it and the next one proposed.
  func fillIn(_ hand: Hand) throws {
    try fillInFromClose(hand)
    // All of its width, with the margin beside it.
    lay(0, left: 0, top: 12, zoom: 1.65, in: hand)
  }

  /// The same as close as the app comes to a blank by itself.
  func fillInFromClose(_ hand: Hand) throws {
    let file = try place(for: "New patient")
    try Papers.form().write(to: file)
    try open(file, in: hand)
    if !hand.model.marginIsOpen { hand.choose("Show Margin") }
    hand.model.goThrough()
    hand.settle(1.5)
    for _ in 0..<2 {
      hand.press(.enter)
      hand.settle(1.2)
    }
  }
}
