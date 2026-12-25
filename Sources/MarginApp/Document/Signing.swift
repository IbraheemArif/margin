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
  func askForSignature() { sheet = .signature(nil) }

  /// The one that is used next.
  var nextSignature: [InkStroke]? { person.signatures.first?.strokes }

  /// The signature was drawn. It is kept, and goes where it was wanted.
  public func keepSignature(_ strokes: [InkStroke]) {
    guard Signature(StoredSignature(strokes: strokes)) != nil, person.add(strokes) else { return }
    padInk = []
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
    if signsAll { return signAll() }
    // Nobody has said yet where it goes.
    choose(.sign)
  }

  // MARK: Everywhere at once

  /// The lines that are signed all at once: the person's own, as far as one can know. See `Signers`.
  var linesToSign: [BlankPlace] { signers.own }

  /// The dates beside them.
  var datesToSign: [(place: BlankPlace, value: String)] { offered(skipping: goingThrough?.decided ?? []).dates }

  /// Signs those lines and writes today's date beside them, in one step for undo. Where several people sign and nobody
  /// knows yet which of them this is, it only leads to the lines.
  public func signAll() {
    endTyping()
    guard let name = person.signatures.first.flatMap({ Signature($0) }) else {
      signsAll = true
      sheet = .signature(nil)
      return
    }
    signsAll = false
    guard !linesToSign.isEmpty else { return goToLines() }
    let (lines, dates) = (linesToSign, datesToSign)
    let gesture = Packet.Gesture()
    var steps = lines.compactMap { line -> (area: CGRect, step: WalkStep)? in
      guard let blank = blank(at: line), let page = page(line.page) else { return nil }
      let mark = Mark.signature(name, along: blank).whole(on: page.size)
      let step = WalkStep(page: page.id, mark: mark) { [weak self] in
        self?.change { try $0.add(mark, to: page.id, during: gesture) }
      }
      return (blank.area, step)
    }
    steps += dates.compactMap { place, value in
      guard let area = blank(at: place)?.area else { return nil }
      return step(filling: place, with: value, during: gesture).map { (area, $0) }
    }
    if tool == .sign { tool = nil }
    // From the top to the bottom, with each date after the name it belongs to.
    let order = steps.sorted { a, b in
      let (first, second) = (packet.index(of: a.step.page) ?? 0, packet.index(of: b.step.page) ?? 0)
      if first != second { return first < second }
      if abs(a.area.midY - b.area.midY) > 14 { return a.area.midY > b.area.midY }
      return a.area.minX < b.area.minX
    }
    walk(order.map(\.step)) { [weak self] in
      self?.desk?.handChanged()
    }
  }

  /// The signature that stands on a line.
  func signature(on place: BlankPlace) -> Mark? {
    page(place.page).flatMap { signature(on: place.blank, of: $0, among: blanks(on: $0)) }
  }

  func signature(on line: FormBlank.ID, of page: Page, among blanks: [FormBlank]) -> Mark? {
    page.marks.first { self.line(under: $0, on: page, among: blanks)?.id == line }
  }

  /// The line that a signature was put on. Lines can be closer together than a name is high, so it is
  /// the one that it stands nearest to.
  private func line(under mark: Mark, on page: Page, among blanks: [FormBlank]) -> FormBlank? {
    guard case .signature(let name) = mark.kind else { return nil }
    return blanks.filter {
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
      mark = Mark.signature(name, along: blank)
      id = place.page
    case .point(let point, let page):
      guard let room = self.page(page)?.roomToSign(name, at: point) else { return }
      mark = Mark.signature(name, on: room.start, height: room.height)
      id = page
    }
    guard let page = page(id), change({ try $0.add(mark.whole(on: page.size), to: id) }) else {
      return
    }
    // It may have to go a little further, so it is selected, and the next click lets go of it.
    if tool == .sign { tool = nil }
    select(mark.id)
  }
}

extension Mark {
  /// It may rise above the space meant for it, as real ones do, and stands on the line.
  fileprivate static func signature(_ name: Signature, along blank: FormBlank) -> Mark {
    // In a box it stays inside of it.
    if let foot = blank.writing?.foot {
      return Mark.signature(
        name, on: CGPoint(x: blank.area.minX + 6, y: blank.area.minY + foot),
        height: min(max(blank.area.height - 2 * foot, 12), 60), width: max(blank.area.width - 12, 24))
    }
    return Mark.signature(
      name, on: CGPoint(x: blank.area.minX + 6, y: blank.area.minY),
      height: min(max(blank.area.height * 1.25, 24), 52), width: max(blank.area.width - 12, 24))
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
