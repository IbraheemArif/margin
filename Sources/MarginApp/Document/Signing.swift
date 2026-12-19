import CoreGraphics
import Foundation
import MarginCore
import MarginUI

// Putting a name on a line.

extension DocumentModel {
  /// Signs a place, or asks for a signature first if there is none yet. A line that is signed isn't
  /// signed again.
  public func sign(_ place: SignPlace) {
    if case .blank(let line) = place, let signed = signature(on: line) { return select(signed.id) }
    guard let name = person.signatures.first.flatMap({ Signature($0) }) else {
      sheet = .signature(place)
      return
    }
    put(name, on: place)
  }

  /// To draw a signature, or to choose another one of those that are kept.
  func askForSignature() {
    endTyping()
    sheet = .signature(nil)
  }

  /// The one that is used next.
  var nextSignature: [InkStroke]? { person.signatures.first?.strokes }

  /// The signature was drawn. It is kept, and goes where it was wanted.
  public func keepSignature(_ strokes: [InkStroke]) {
    guard Signature(StoredSignature(strokes: strokes)) != nil else { return }
    person.add(strokes)
    useNextSignature()
  }

  public func useSignature(_ id: StoredSignature.ID) {
    person.prefer(id)
    useNextSignature()
  }

  private func useNextSignature() {
    guard case .signature(let place) = sheet else { return }
    sheet = nil
    if let place { return sign(place) }
    // Nobody has said yet where it goes.
    signingHint = nil
    choose(.sign)
  }

  /// Says once in a document what to do with Sign in hand, unless something else is being said.
  func sayHowToSign() {
    guard signingHint == nil, message == nil else { return }
    say(Words.current.signature.whereToPut)
    signingHint = message?.id
  }

  func unsayHowToSign() { if let signingHint, message?.id == signingHint { message = nil } }

  /// The signature that stands on a line.
  func signature(on place: BlankPlace) -> Mark? {
    page(place.page).flatMap { page in
      page.marks.first { line(under: $0, on: page)?.id == place.blank }
    }
  }

  /// The line that a signature was put on. Lines can be closer together than a name is high, so it is
  /// the one that it stands nearest to.
  private func line(under mark: Mark, on page: Page) -> FormBlank? {
    guard case .signature(let name) = mark.kind else { return nil }
    return blanks(on: page.id).filter {
      $0.kind == .signature && name.frame.intersects($0.area.insetBy(dx: -4, dy: -12))
    }.min {
      name.distance(toFootOf: $0.area, lying: page.turn)
        < name.distance(toFootOf: $1.area, lying: page.turn)
    }
  }

  private func put(_ name: Signature, on place: SignPlace) {
    let mark: Mark
    let id: Page.ID
    switch place {
    case .blank(let place):
      guard let blank = blank(at: place) else { return }
      // It may rise above the space meant for it, as real ones do, and stands on the line.
      mark = Mark.signature(
        name, on: CGPoint(x: blank.area.minX + 6, y: blank.area.minY),
        height: min(max(blank.area.height * 1.25, 24), 52),
        width: max(blank.area.width - 12, 24))
      id = place.page
    case .point(let point, let page):
      mark = Mark.signature(name, on: point, height: 40, width: 180)
      id = page
    }
    guard let page = page(id), change({ try $0.add(mark.whole(on: page.size), to: id) }) else {
      return
    }
    // It may have to go a little further, so it is selected, and the next click lets go of it.
    if tool == .sign { tool = nil }
    unsayHowToSign()
    select(mark.id)
  }
}

extension Signature {
  /// How far the line on the signature pad is from its top, in the pad's own points.
  static let padLine: CGFloat = 186

  /// The pad measures from its top, and pages from their foot.
  init?(_ stored: StoredSignature) {
    self.init(
      stored.strokes.map { stroke in
        stroke.points.map { Point(x: $0.x, y: -$0.y, width: $0.width) }
      }, baseline: -Self.padLine)
  }
}

extension DocumentModel {
  package var signatureCount: Int { person.signatures.count }
}
