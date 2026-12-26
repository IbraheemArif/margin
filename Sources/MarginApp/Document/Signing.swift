import CoreGraphics
import Foundation
import MarginCore
import MarginUI

// Putting a name on a line.

extension DocumentModel {
  /// Signs a place. Without a signature it asks for one first, and if something speaks against the one in use, who signs
  /// here: see `WhoSigns`. Every way of signing one line comes through here. A line that is signed isn't signed again.
  public func sign(_ place: SignPlace) {
    letGoOfTaken()
    signOrAsk(place)
  }

  /// The same with one that somebody has just put there from *Yours*.
  func sign(_ place: SignPlace, taking taken: StoredSignature.ID) {
    take(taken)
    signOrAsk(place)
  }

  private func signOrAsk(_ place: SignPlace) {
    guard let inUse = person.signatures.first?.id else {
      if case .blank(let line) = place, let signed = signature(on: line) { return select(signed.id) }
      sheet = .signature(place)
      return
    }
    guard case .blank(let line) = onLine(place, inUse), signature(on: line) == nil else {
      return sign(place, with: inUse)
    }
    let standing = standing()
    guard standing.unread.isEmpty else { return read(standing.unread, before: line) }
    decide(line, standing)
  }

  /// One from *Yours* isn't in hand any more once it was put down, also if the question who signs there was left without an
  /// answer.
  private func letGoOfTaken() {
    if tool != .sign, carried == nil, lineToDecide == nil { takenSignature = nil }
  }

  /// Signs a line, or asks who does if something speaks against the signature in use.
  func decide(_ line: BlankPlace, _ standing: Standing) {
    guard let inUse = person.signatures.first?.id else { return }
    let place = SignPlace.blank(line)
    switch hand(for: line, standing) {
    case .ask(let reason): ask(reason, at: line)
    case .signature(let id): sign(place, with: id)
    case nil: sign(place, with: inUse)
    }
  }

  /// The same with one signature, which is in use from then on.
  ///
  /// - Parameter before: The one that was in use, if it isn't any more.
  private func sign(_ place: SignPlace, with id: StoredSignature.ID, insteadOf before: StoredSignature.ID? = nil) {
    let place = onLine(place, id)
    lineToDecide = nil
    if case .blank(let line) = place, let signed = signature(on: line) { return select(signed.id) }
    guard let name = person.signatures.first(where: { $0.id == id }).flatMap({ Signature($0) }) else { return }
    let before = before ?? person.signatures.first?.id
    person.prefer(id)
    guard let mark = put(name, on: place) else { return }
    remember(id, insteadOf: before, on: mark.page, mark.id, step: packet.stepCount)
  }

  func sign(_ line: BlankPlace, with id: StoredSignature.ID) { sign(.blank(line), with: id) }

  /// The line to sign that a signature would stand on if it was put down at a point: beside a line and over it, people mean
  /// that line. If there is none, or somebody has signed it, it stays the point.
  private func onLine(_ place: SignPlace, _ id: StoredSignature.ID) -> SignPlace {
    guard case .point(let point, let there) = place, let page = page(there),
      let name = person.signatures.first(where: { $0.id == id }).flatMap({ Signature($0) })
    else { return place }
    let blanks = blanks(on: page)
    guard blanks.contains(where: { $0.kind == .signature }),
      let line = line(under: mark(of: name, at: point, on: page), on: page, among: blanks),
      signature(on: line.id, of: page, among: blanks) == nil
    else { return place }
    return .blank(BlankPlace(page: page.id, blank: line.id))
  }

  private func mark(of name: Signature, at point: CGPoint, on page: Page) -> Mark {
    let room = page.roomToSign(name, at: point)
    return Mark.signature(name, on: room.start, height: room.height).whole(on: page.size)
  }

  /// So that undo brings back the signature that was in use before.
  ///
  /// - Parameter step: Which step the signature was put there in.
  private func remember(
    _ id: StoredSignature.ID, insteadOf before: StoredSignature.ID?, on page: Page.ID, _ mark: Mark.ID, step: Int
  ) {
    takenSignature = nil
    guard let before, before != id else { return }
    // What was undone before can't be done again.
    chosenSignatures.removeAll { $0.step >= step }
    chosenSignatures.append(ChosenSignature(step: step, page: page, mark: mark, before: before, after: id))
  }

  /// To draw a signature, or to choose another one of those that are kept.
  func askForSignature() { sheet = .signature(nil) }

  /// The one that is used next.
  var nextSignature: [InkStroke]? { person.signatures.first?.strokes }

  /// The signature was drawn. It is kept, and goes where it was wanted.
  public func keepSignature(_ strokes: [InkStroke]) {
    let before = person.signatures.first?.id
    guard Signature(StoredSignature(strokes: strokes)) != nil, person.add(strokes) else { return }
    padInk = []
    if let new = person.signatures.first?.id { use(new, insteadOf: before) }
  }

  public func useSignature(_ id: StoredSignature.ID) { use(id, insteadOf: person.signatures.first?.id) }

  /// Somebody has said on the pad which signature it is, so nobody is asked again.
  private func use(_ id: StoredSignature.ID, insteadOf before: StoredSignature.ID?) {
    guard case .signature(let place) = sheet else { return }
    sheet = nil
    if signsAll { return signAll(with: id, insteadOf: before) }
    if let place { return sign(place, with: id, insteadOf: before) }
    // Nobody has said yet where it goes.
    choose(.sign)
    take(id)
  }

  // MARK: Everywhere at once

  /// The lines that are signed all at once: the person's own, as far as one can know. See `Signers`.
  var linesToSign: [BlankPlace] { signers.own }

  /// The dates beside them.
  var datesToSign: [(place: BlankPlace, value: String)] { offered(skipping: goingThrough?.decided ?? []).dates }

  /// Signs those lines and writes today's date beside them, in one step for undo. Where several people sign and nobody
  /// knows yet which of them this is, it only leads to the lines.
  ///
  /// Each line is signed with the signature that stands at that name already, and not simply with the one in use. If
  /// something speaks against that one, somebody is asked first, and from then on the answer counts for all of them.
  ///
  /// - Parameters:
  ///   - chosen: What somebody has answered to that, or just drawn for it.
  ///   - before: The one that was in use, if it isn't any more.
  public func signAll(with chosen: StoredSignature.ID? = nil, insteadOf before: StoredSignature.ID? = nil) {
    endTyping()
    guard !person.signatures.isEmpty else {
      signsAll = true
      sheet = .signature(nil)
      return
    }
    signsAll = false
    guard !linesToSign.isEmpty else { return goToLines() }
    letGoOfTaken()
    let (lines, standing) = (linesToSign, standing())
    var hands: [(line: BlankPlace, id: StoredSignature.ID)] = []
    for line in lines {
      if let chosen {
        hands.append((line, signatureNamed(at: line, besides: chosen, standing) ?? chosen))
        continue
      }
      switch hand(for: line, standing, isAlong: true) {
      case .signature(let id): hands.append((line, id))
      case .ask(let reason): return ask(reason, at: line, isForAll: true)
      case nil: continue
      }
    }
    let ids = Set(hands.map(\.id))
    let main = chosen ?? (ids.count == 1 ? ids.first : person.signatures.first?.id)
    let dates = datesToSign.filter { isDated($0.place, with: main) }
    let names = Dictionary(
      person.signatures.compactMap { stored in
        ids.contains(stored.id) ? Signature(stored).map { (stored.id, $0) } : nil
      }, uniquingKeysWith: { first, _ in first })
    let gesture = Packet.Gesture()
    var steps = hands.compactMap { line, id -> (area: CGRect, step: WalkStep)? in
      guard let name = names[id], let blank = blank(at: line), let page = page(line.page) else { return nil }
      let mark = Mark.signature(name, along: blank).whole(on: page.size)
      let step = WalkStep(page: page.id, mark: mark) { [weak self] in
        self?.change { try $0.add(mark, to: page.id, during: gesture) }
      }
      return (blank.area, step)
    }
    if let main, chosen != nil || ids.count == 1, let first = steps.first?.step {
      let before = before ?? person.signatures.first?.id
      person.prefer(main)
      remember(main, insteadOf: before, on: first.page, first.mark.id, step: packet.stepCount + 1)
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

  /// Whether a date is written while everything is signed with one signature: beside a line that is signed now, or was
  /// signed with the same one. Beside anybody else's it would say when they have signed.
  private func isDated(_ date: BlankPlace, with id: StoredSignature.ID?) -> Bool {
    guard let line = signers.line(ofDate: date), let name = signature(on: line)?.nameWritten else { return true }
    return person.signatures.first { $0.id == id }.flatMap { Signature($0) }?.isSame(as: name) == true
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
  func line(under mark: Mark, on page: Page, among blanks: [FormBlank]) -> FormBlank? {
    guard case .signature(let name) = mark.kind else { return nil }
    return blanks.filter {
      $0.kind == .signature && name.frame.intersects($0.area.insetBy(dx: -4, dy: -12))
    }.min {
      name.distance(toFootOf: $0.area, lying: page.turn)
        < name.distance(toFootOf: $1.area, lying: page.turn)
    }
  }

  /// Returns the mark, or nil if it couldn't be put there.
  private func put(_ name: Signature, on place: SignPlace) -> (page: Page.ID, id: Mark.ID)? {
    let mark: Mark
    let id: Page.ID
    switch place {
    case .blank(let place):
      guard let blank = blank(at: place) else { return nil }
      mark = Mark.signature(name, along: blank)
      id = place.page
    case .point(let point, let page):
      guard let there = self.page(page).flatMap({ self.mark(of: name, at: point, on: $0) }) else { return nil }
      (mark, id) = (there, page)
    }
    guard let page = page(id), change({ try $0.add(mark.whole(on: page.size), to: id) }) else {
      return nil
    }
    // It may have to go a little further, so it is selected, and the next click lets go of it.
    if tool == .sign { tool = nil }
    select(mark.id)
    return (id, mark.id)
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
  /// Every line to sign, whoever's it is and whether it is signed or not.
  package var placesToSign: [BlankPlace] { allBlanks.filter { $0.blank.kind == .signature }.map(\.place) }
  package var signatureInUse: Signature? { person.signatures.first.flatMap { Signature($0) } }
}
