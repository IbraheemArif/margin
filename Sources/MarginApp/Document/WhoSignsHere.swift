import FormReading
import Foundation
import MarginCore
import MarginUI

// Whoever comes second doesn't sign with the first one's name. A click signs at once, unless something is known that
// speaks against the signature in use. Then somebody is asked, once for each name.
//
// It follows from the document each time: from the signatures on it, and the names at their lines. What it makes of who
// somebody is stays in memory and is never written down.

/// The question *Who signs here?*
public struct WhoSigns: Equatable, Sendable {
  /// Each time it is asked it is another question, also if the last one is still on its way out.
  let id = UUID()
  /// The line in hand.
  public let place: BlankPlace
  let reason: Reason
  /// Every line of this person is to be signed with the answer, and not only this one.
  var isForAll = false

  /// What speaks against the signature in use.
  enum Reason: Equatable, Sendable {
    /// Another name stands at the line.
    case name(String)
    /// The line is for one party, and the signature stands at the line of another.
    case party(String, signedLast: String)
    /// Several lines of one party stand together, and the signature stands at another one of them.
    case together(Words.Side)
    /// A page is signed, and reading it takes too long to wait for who that was.
    case unread(page: Int)
  }
}

/// What is said at a line about who signs there.
struct SignedLine {
  let place: BlankPlace
  /// What is printed there and what somebody typed. If there is nothing of the kind, the names in the heading over it.
  let names: [SignerName]
  /// They stand at the line itself. A heading can have words in it that nobody would take for anything but a name, so it
  /// only tells two lines apart.
  let isNamed: Bool
  /// As it is printed, and for comparing.
  let role: String?
  let party: SignerParty?
  /// What is said there if no party is known, such as `Physician`. Only a click asks for it.
  let caption: SignerCaption?
  /// Which lines of its party it stands together with on its page.
  let group: Int?
  /// On the page as its print runs.
  let area: CGRect

  init(_ blank: FormBlank, typed: [String], at place: BlankPlace, lying turn: QuarterTurn = .none) {
    self.place = place
    let own = ((blank.signer?.names ?? []) + typed).compactMap(SignerName.init(part:))
    isNamed = !own.isEmpty
    names = isNamed ? own : (blank.signer?.likelyNames ?? []).compactMap(SignerName.init(part:))
    role = blank.signer?.party ?? blank.signer?.words
    party = blank.signer?.party.flatMap(SignerParty.init)
    caption = blank.signer?.words.flatMap(SignerCaption.init)
    group = blank.signer?.group
    area = turn.upright(blank.area)
  }

  /// Whether the same person is certainly named there.
  func hasName(of other: SignedLine) -> Bool {
    names.contains { name in other.names.contains { $0.isCertainly(name) } }
  }

  /// Whether it can be the same person.
  func mayHaveName(of other: SignedLine) -> Bool {
    names.contains { name in other.names.contains { $0.mayBe(name) } }
  }

  func standsTogether(with other: SignedLine) -> Bool {
    group != nil && group == other.group && place.page == other.place.page && place != other.place
  }

  /// Where another line is, seen from this one.
  func side(of other: SignedLine) -> Words.Side {
    if abs(area.midY - other.area.midY) < 8 { return .beside }
    return other.area.midY > area.midY ? .above : .below
  }

  func hasParty(of other: SignedLine, isAlong: Bool) -> Bool { party(besides: other, isAlong) == .same }

  /// Whether a line is certainly for somebody else: it has another name, or is for another party.
  ///
  /// - Parameter isAlong: Nobody has clicked it. Then only parties count that are known.
  func isForSomebodyElse(than other: SignedLine, isAlong: Bool = false) -> Bool {
    if !names.isEmpty, !other.names.isEmpty {
      if !mayHaveName(of: other) { return true }
      // The same heading can stand over the lines of two parties.
      if isNamed, other.isNamed { return false }
    }
    return party(besides: other, isAlong) == .different
  }

  /// Whether two lines are for the same party. Nil if one of them doesn't say.
  private func party(besides other: SignedLine, _ isAlong: Bool) -> Blank.Sameness? {
    if let party, let theirs = other.party {
      // `Director` and `Secretary` under the same heading are two people as well.
      let areTwo = caption.flatMap { said in other.caption.map(said.isSame) } == .different
      return areTwo && !isAlong ? .different : party.isSame(as: theirs)
    }
    guard !isAlong, let said = caption ?? role.flatMap(SignerCaption.init),
      let theirs = other.caption ?? other.role.flatMap(SignerCaption.init)
    else { return nil }
    return said.isSame(as: theirs)
  }

  fileprivate func distance(to other: SignedLine) -> CGFloat {
    hypot(area.midX - other.area.midX, area.midY - other.area.midY)
  }
}

/// Where each kept signature stands in a document.
struct Standing {
  /// A place where one stands: a line, or anywhere on a page.
  struct Spot {
    let page: Page.ID
    let line: SignedLine?
  }

  private(set) var spots: [StoredSignature.ID: [Spot]] = [:]
  /// Pages with one of them on it that nobody has looked through yet. Whose line it is there can't be known before that.
  private(set) var unread: [Page.ID] = []

  func lines(of id: StoredSignature.ID) -> [SignedLine] { spots[id]?.compactMap(\.line) ?? [] }

  /// Whether a signature stands at the name of a line already. A heading isn't enough: the same one can stand over the lines
  /// of two people.
  func isNamed(_ id: StoredSignature.ID, as line: SignedLine) -> Bool {
    line.isNamed && lines(of: id).contains { $0.isNamed && $0.hasName(of: line) }
  }

  func mayBeNamed(_ id: StoredSignature.ID, as line: SignedLine) -> Bool {
    line.isNamed && lines(of: id).contains { $0.isNamed && $0.mayHaveName(of: line) }
  }

  mutating func add(_ spot: Spot, of id: StoredSignature.ID) { spots[id, default: []].append(spot) }
  mutating func add(unread page: Page.ID) { if unread.last != page { unread.append(page) } }
}

/// A signature that wasn't the one in use before somebody signed with it. If that is undone, the one from before is in use
/// again.
struct ChosenSignature {
  /// Which step that was. Undoing another one can take the same mark away or bring it back, and says nothing about who is
  /// here.
  let step: Int
  let page: Page.ID
  let mark: Mark.ID
  let before: StoredSignature.ID
  let after: StoredSignature.ID
}

extension DocumentModel {
  /// Which signature a line is signed with.
  enum Hand: Equatable {
    case signature(StoredSignature.ID)
    case ask(WhoSigns.Reason)
  }

  /// Nil if there is no signature yet, or no such line.
  ///
  /// - Parameter isAlong: Nobody has clicked this line: it is signed along with others. Then only a name counts that is
  ///   certainly the same one. For a click it is enough if it can be.
  func hand(for place: BlankPlace, _ standing: Standing, isAlong: Bool = false) -> Hand? {
    guard let line = signedLine(at: place), let inUse = person.signatures.first?.id else { return nil }
    let own = standing.lines(of: inUse)
    let others = person.signatures.dropFirst().map(\.id)
    func isForSomebodyElse(than other: SignedLine) -> Bool { line.isForSomebodyElse(than: other, isAlong: isAlong) }
    if !line.names.isEmpty {
      if own.contains(where: { line.hasName(of: $0) && !isForSomebodyElse(than: $0) }) { return .signature(inUse) }
      // Whoever has signed at this name does so again, also if somebody else has signed since. But a signature that was
      // only just taken in hand, and stands nowhere yet, is meant.
      let isMeant = own.isEmpty && takenSignature == inUse
      if !isMeant, let before = others.first(where: { standing.isNamed($0, as: line) }) { return .signature(before) }
      if !isAlong {
        if own.contains(where: { line.mayHaveName(of: $0) && !isForSomebodyElse(than: $0) }) {
          return .signature(inUse)
        }
        let maybe = others.filter { standing.mayBeNamed($0, as: line) }
        if !isMeant, maybe.count == 1 { return .signature(maybe[0]) }
      }
    }
    // The flatmate signs right under the first one, and nothing says who is who.
    if let neighbour = own.filter(line.standsTogether).min(by: { line.distance(to: $0) < line.distance(to: $1) }) {
      return .ask(line.names.first.map { .name($0.text) } ?? .together(line.side(of: neighbour)))
    }
    if line.names.isEmpty {
      guard own.contains(where: isForSomebodyElse), !own.contains(where: { line.hasParty(of: $0, isAlong: isAlong) })
      else { return .signature(inUse) }
      // The same party on another page is certain, if it is known: there can be a `Director` on both sides. On the same page
      // it can be somebody else, as for `Signers`.
      let before = others.filter { standing.lines(of: $0).contains { line.hasParty(of: $0, isAlong: true) } }
      if before.count == 1, isAlone(line),
        standing.lines(of: before[0]).allSatisfy({
          !$0.hasParty(of: line, isAlong: true) || $0.place.page != place.page
        })
      {
        return .signature(before[0])
      }
    } else {
      let kept = person.namesOfAnyKind
      let isAnother = own.contains { isAlong && !$0.names.isEmpty || isForSomebodyElse(than: $0) }
      guard isAnother || line.isNamed && !kept.isEmpty && !line.isNamed(anyOf: kept) else { return .signature(inUse) }
    }
    if let name = line.names.first { return .ask(.name(name.text)) }
    let (role, last) = (line.role ?? "", own.last(where: isForSomebodyElse)?.role ?? "")
    // `Your signature` isn't what anybody is called.
    let isSaid = [role, last].contains { SignerCaption($0)?.isYou == true }
    return .ask(isSaid ? .name(role) : .party(role, signedLast: last))
  }

  /// Nobody else of its party signs on the page of a line.
  private func isAlone(_ line: SignedLine) -> Bool {
    let same = known[line.place.page]?.signing.filter {
      $0.blank.kind == .signature
        && line.hasParty(
          of: SignedLine($0.blank, typed: [], at: BlankPlace(page: line.place.page, blank: $0.blank.id)), isAlong: true)
    }
    return same?.count == 1
  }

  private func signedLine(at place: BlankPlace) -> SignedLine? {
    guard let blank = blank(at: place), blank.kind == .signature else { return nil }
    let typed = known[place.page]?.signing.first { $0.blank.id == place.blank }?.typed
    return SignedLine(blank, typed: typed ?? [], at: place, lying: page(place.page)?.turn ?? .none)
  }

  /// Where every signature stands that is still kept, from the first page to the last.
  func standing() -> Standing {
    let kept = person.signatures.compactMap { stored in Signature(stored).map { (id: stored.id, name: $0) } }
    var standing = Standing()
    guard !kept.isEmpty else { return standing }
    for page in packet.pages {
      let placed = page.marks.filter(\.isSignature)
      guard !placed.isEmpty else { continue }
      let blanks = known[page.id]?.blanks ?? []
      let typed = Dictionary(
        (known[page.id]?.signing ?? []).map { ($0.blank.id, $0.typed) }, uniquingKeysWith: { first, _ in first })
      for mark in placed {
        guard let name = mark.nameWritten, let id = kept.first(where: { $0.name.isSame(as: name) })?.id else {
          continue
        }
        let line = line(under: mark, on: page, among: blanks).map {
          SignedLine($0, typed: typed[$0.id] ?? [], at: BlankPlace(page: page.id, blank: $0.id), lying: page.turn)
        }
        standing.add(Standing.Spot(page: page.id, line: line), of: id)
        if lookedThrough.contains(page.id) || unreadForms.contains(page.id) { standing.add(unread: page.id) }
      }
    }
    return standing
  }

  /// The signature that stands at the name of a line already, if somebody has said that all are to be signed with another
  /// one.
  func signatureNamed(
    at place: BlankPlace, besides chosen: StoredSignature.ID, _ standing: Standing
  ) -> StoredSignature.ID? {
    guard let line = signedLine(at: place), !standing.isNamed(chosen, as: line) else { return nil }
    return person.signatures.first { $0.id != chosen && standing.isNamed($0.id, as: line) }?.id
  }

  // MARK: Reading first

  /// Somebody has clicked a line, and pages that are signed are still to be read. Who signed there can speak against the
  /// signature in use, so they are read before all others, and then the line is signed or asked about. That is mostly one
  /// page, and nobody notices. A scan can take longer: after two seconds it is asked in any case.
  func read(_ pages: [Page.ID], before line: BlankPlace) {
    let isUnderWay = lineToDecide == line
    lineToDecide = line
    if activeBlank != line, goingThrough == nil { goToBlank(line, isInView: true) }
    guard !isUnderWay else { return }
    Task { [engines, weak self] in
      for id in pages {
        guard let page = self?.page(id), self?.lineToDecide == line else { return }
        guard let found = try? await engines.forms.read(page, isAsked: true) else { continue }
        self?.take(found, on: id)
        self?.lookedThrough.remove(id)
      }
      self?.decideNow(line)
    }
    Task { [weak self] in
      try? await Task.sleep(for: .seconds(2))
      self?.decideNow(line)
    }
  }

  private func decideNow(_ line: BlankPlace) {
    guard lineToDecide == line else { return }
    lineToDecide = nil
    // Whoever has opened something else meanwhile, or signed there, has gone on.
    guard !isClosed, sheet == nil, blank(at: line) != nil, signature(on: line) == nil else { return }
    let standing = standing()
    if let page = standing.unread.lazy.compactMap({ self.packet.index(of: $0) }).first {
      ask(.unread(page: page + 1), at: line)
    } else {
      decide(line, standing)
    }
  }

  // MARK: Asking

  /// Opens the question over the line it is about.
  func ask(_ reason: WhoSigns.Reason, at place: BlankPlace, isForAll: Bool = false) {
    if activeBlank != place, goingThrough == nil { goToBlank(place, isInView: true) }
    sheet = .whoSigns(WhoSigns(place: place, reason: reason, isForAll: isForAll))
  }

  /// Somebody has answered with one of the kept signatures.
  public func signHere(with id: StoredSignature.ID) {
    guard case .whoSigns(let question) = sheet, person.signatures.contains(where: { $0.id == id }) else { return }
    sheet = nil
    if question.isForAll { signAll(with: id) } else { sign(question.place, with: id) }
  }

  /// Somebody new is here, or the right one isn't among those that are kept.
  func drawForQuestion() {
    guard case .whoSigns(let question) = sheet else { return }
    signsAll = question.isForAll
    sheet = .signature(.blank(question.place))
  }

  /// What becomes of a name on the pad: it is only said that it goes on a line if it does so at once.
  var goalOfPad: SignatureGoal {
    func line(_ place: BlankPlace) -> SignatureGoal {
      packet.index(of: place.page).map { .line(page: $0 + 1) } ?? .keep
    }
    guard case .signature(let place) = sheet else { return .keep }
    if signsAll, let first = linesToSign.first {
      return linesToSign.count == 1 ? line(first) : .lines(linesToSign.count)
    }
    return switch place {
    case .blank(let place): line(place)
    case .point(_, let page): packet.index(of: page).map { .page($0 + 1) } ?? .keep
    case nil: .keep
    }
  }

  /// There is something on the pad, and the pad is what is seen. A press beside it doesn't close it then.
  var hasInkInSight: Bool { if case .signature = sheet { hasInk } else { false } }

  /// The kept signatures and where each stands, the one used last first.
  func signaturesToChoose(_ question: WhoSigns) -> [SignatureChoice] {
    let standing = standing()
    return person.signatures.map { stored in
      SignatureChoice(
        signature: KeptSignature(id: stored.id.uuidString, strokes: stored.strokes),
        places: places(of: standing.spots[stored.id] ?? []))
    }
  }

  /// *Nora Ellis, page 2*. Where nobody is named it is the party, and elsewhere only the page.
  private func places(of spots: [Standing.Spot]) -> [Words.SignedPlace] {
    var places: [Words.SignedPlace] = []
    for spot in spots {
      guard let number = packet.index(of: spot.page).map({ $0 + 1 }) else { continue }
      let name = spot.line?.names.first?.text ?? spot.line?.role
      if let index = places.firstIndex(where: { $0.name == name }) {
        if places[index].pages.last != number { places[index].pages.append(number) }
      } else {
        places.append(Words.SignedPlace(name: name, pages: [number]))
      }
    }
    // Where somebody is named says more than the number of a page.
    return places.filter { $0.name != nil } + places.filter { $0.name == nil }
  }

  /// Every kept signature stands at the line of somebody else, so whoever is here now has none yet.
  func isSomebodyNew(_ question: WhoSigns) -> Bool {
    guard let line = signedLine(at: question.place) else { return false }
    let standing = standing()
    return person.signatures.allSatisfy { stored in
      standing.lines(of: stored.id).contains { line.isForSomebodyElse(than: $0) }
    }
  }

  func words(for reason: WhoSigns.Reason) -> String {
    let words = Words.current.signature
    return switch reason {
    case .name(let name): words.lineSays(name)
    case .party(let party, let last): words.lineIsFor(party, last)
    case .together(let side): words.signedNextToIt(side)
    case .unread(let page): words.signedUnread(page)
    }
  }

  // MARK: Undo

  /// The signature that was chosen for its line in the step that is about to be undone or done again.
  func chosen(isBack: Bool) -> ChosenSignature? {
    let step = isBack ? packet.stepCount : packet.stepCount + 1
    // Another step can have taken the place of one that was undone.
    return chosenSignatures.last { $0.step == step && stands($0) == isBack }
  }

  /// That was done. Undo has taken the signature away, or Redo has brought it back, and what was in use before is so again.
  func follow(_ chosen: ChosenSignature, isBack: Bool) {
    let (from, to) = isBack ? (chosen.after, chosen.before) : (chosen.before, chosen.after)
    guard stands(chosen) != isBack, person.signatures.first?.id == from else { return }
    person.prefer(to)
    // Whose line is whose follows from it, and the desk has drawn its margin already.
    if person.signatures.first?.id != from { desk?.handChanged() }
  }

  private func stands(_ chosen: ChosenSignature) -> Bool { page(chosen.page)?[chosen.mark] != nil }
}

extension SignedLine {
  fileprivate func isNamed(anyOf kept: [SignerName]) -> Bool {
    names.contains { name in kept.contains { $0.mayBe(name) } }
  }
}

extension Person {
  /// Every name that is kept in *Yours*, whole or in parts.
  var namesOfAnyKind: [SignerName] {
    [DetailKind.name, .givenName, .familyName].flatMap { every[$0] ?? [] }.compactMap(SignerName.init(part:))
  }
}
