import AppKit
import DeskKit
import MarginApp
import MarginCore
import MarginUI
import PDFKit
import SwiftUI

// Two papers from the life of a made-up person, which the app draws itself: the statement of her bank with the number of
// her account, and the agreement about her home in the last look.

extension SitePictures {
  /// The number of the account as it is printed. Nobody has it.
  nonisolated static let account = "4471 0092 8835"

  func drawStatement() throws {
    if isWanted("statement") { try drawStatementFiles() }
    if isWanted("look") { try drawLook() }
  }

  // MARK: The statement

  func openStatement(in hand: Hand) throws {
    let file = try place(for: "Statement")
    try Papers.statement().write(to: file)
    try open(file, isForm: false, in: hand)
    hand.wait { !hand.desk.wordsAreMissing }
  }

  /// Draws over the number with *Black out*, as one goes over it with a pen.
  func blackOutAccount(in hand: Hand) {
    hand.model.pickUp(.blackOut)
    hand.drag(from: hand.onPage(0, 74, 290), to: hand.onPage(0, 172, 290))
    hand.settle(0.6)
  }

  /// The one she keeps and the one she sends, both as the app saves them.
  private func drawStatementFiles() throws {
    let (kept, sent) = (try example("statement-kept"), try example("statement-sent"))
    let sitting = sit()
    let hand = sitting.hand
    try openStatement(in: hand)
    try save(hand, to: kept)
    blackOutAccount(in: hand)
    try save(hand, to: sent)
    sitting.quit()
    guard PDFDocument(url: sent)?.pageCount == 1, Self.finds("4471", in: kept), Self.finds(Self.account, in: kept)
    else {
      throw Problem.notThere(Self.account)
    }
    // Four digits alone can stand among the numbers a PDF is held together with. What counts there is the whole number.
    let parts = Self.account.split(separator: " ").map(String.init)
    let bytes = try Data(contentsOf: sent)
    let isLeft = [Self.account, parts.joined()].contains { bytes.range(of: Data($0.utf8)) != nil }
    if isLeft || parts.contains(where: { Self.finds($0, in: sent) }) { throw Problem.stillSays(sent.lastPathComponent) }
    print("statement")
  }

  /// Whether a search in another program finds it.
  private static func finds(_ words: String, in file: URL) -> Bool {
    PDFDocument(url: file).map { !$0.findString(words, withOptions: .caseInsensitive).isEmpty } ?? false
  }

  // MARK: One last look

  /// The agreement beside what the app says about its copy, and for a phone what it says alone. The paper ends between two
  /// of its lines.
  private func drawLook() throws {
    let app = folder.appending(path: "app")
    // In a large window all of it is larger, and it is shown large.
    try lookOnce(in: CGSize(width: 1760, height: 980), zoom: 1.26) { hand, panel in
      let desk: CGFloat = 28
      let (left, height) = (hand.onPage(0, 0, 0).x - desk, hand.window.frame.height)
      let area = CGRect(x: left, y: hand.underBar, width: panel.maxX + desk - left, height: height - hand.underBar)
      let picture = try part(area, of: pictureWhenStill("look", hand))
      try web.write(picture, to: app.appending(path: "look.webp"), quality: 86)
      let small = (width: 1440, height: Int((1440 * area.height / area.width).rounded()))
      try web.write(picture, to: app.appending(path: "look-1440.webp"), size: small, quality: 86)
    }
    // As low as it can be with all of it in sight. It is shown almost as large as it is, on screens with three pixels to a
    // point.
    UsualMac.pixels = 4
    defer { UsualMac.pixels = 2 }
    try lookOnce(in: CGSize(width: Self.window.width, height: 676), zoom: 1.165) { hand, panel in
      // Without the shadow of the paper, which isn't there. Then there is as much room at the left as at the right.
      let alone = panel.divided(atDistance: 9, from: .minXEdge).remainder
      let picture = try part(alone, of: pictureWhenStill("look", hand))
      try web.write(Self.rounded(picture), to: app.appending(path: "look-phone.webp"), quality: 82)
      try writeRows(of: hand, to: app.appending(path: "look.json"))
    }
    print("look")
  }

  /// Blacks out one detail, leaves the notes out, signs and asks for the copy.
  private func lookOnce(in size: CGSize, zoom: Double, _ work: (_ hand: Hand, _ panel: CGRect) throws -> Void) throws {
    let file = try place(for: "Rental agreement")
    try Papers.agreement().write(to: file)
    let sitting = sit(size: size)
    let hand = sitting.hand
    try open(file, isForm: false, in: hand)
    hand.desk.setZoom(zoom)
    hand.wait { !hand.desk.wordsAreMissing }
    hand.show(0, at: 680, 400)
    hand.model.pickUp(.blackOut)
    hand.drag(from: hand.onPage(0, 75, 675), to: hand.onPage(0, 200, 675))
    hand.model.holdBack([hand.model.packet.pages[2].id])
    hand.settle(0.8)
    hand.show(1, at: 622, 400)
    hand.model.pickUp(.sign)
    hand.click(hand.onPage(1, 400, 622))
    hand.settle(0.5)
    hand.press(.escape)
    hand.show(0, at: 0, hand.underBar + 24)
    hand.command("s", .shift)
    guard hand.wait(60, until: { hand.model.copyToSend != nil }) else { throw Problem.notMade("look") }
    hand.settle(0.6)
    let corner = hand.onPage(0, 612, 0)
    let panel = CGRect(
      x: corner.x, y: corner.y, width: LastLook.width(besideMargin: Measure.margin(in: size)),
      height: size.height - Measure.marginFoot - corner.y)
    try work(hand, panel)
    sitting.quit()
  }

  /// What the panel says, for whoever can't see the pictures.
  private func writeRows(of hand: Hand, to file: URL) throws {
    guard case .lastLook(.ready(let rows)) = hand.model.sheet else { throw Problem.notMade(file.lastPathComponent) }
    let writer = JSONEncoder()
    writer.outputFormatting = [.prettyPrinted]
    try writer.encode(rows.map { ["label": $0.label, "value": $0.value] }).write(to: file)
  }

  /// In points of the window.
  private func part(_ area: CGRect, of picture: CGImage) throws -> CGImage {
    let pixels = CGAffineTransform(scaleX: UsualMac.pixels, y: UsualMac.pixels)
    guard let part = picture.cropping(to: area.applying(pixels).integral) else {
      throw Problem.notMade("look")
    }
    return part
  }

  /// Only the panel, with nothing where its corners are cut.
  private static func rounded(_ picture: CGImage) throws -> CGImage {
    let whole = CGRect(x: 0, y: 0, width: picture.width, height: picture.height)
    guard
      let context = CGContext(
        data: nil, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: 0,
        space: picture.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw SnapshotError.noGraphics }
    // A pixel further in, or the desk around it would show along the curve.
    let shape = RoundedRectangle.rounded(Corner.margin * UsualMac.pixels)
    context.addPath(shape.path(in: whole.insetBy(dx: 1, dy: 1)).cgPath)
    context.clip()
    context.draw(picture, in: whole)
    guard let rounded = context.makeImage() else { throw SnapshotError.noGraphics }
    return rounded
  }
}
