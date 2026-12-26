import CoreGraphics
import Foundation
import MarginCore
import MarginUI

// What lies in the column of saved things, and putting it on a page.

extension DocumentModel {
  static let today = "today"
  private static let signature = "signature "
  static let stamp = "stamp "

  /// Today's date, the signatures, and everything the person has saved.
  public var savedThings: [SavedThing] {
    let blank = activeBlank.flatMap(blank(at:))
    let words = Words.current
    var things = [
      SavedThing(
        id: Self.today, kind: .today, name: words.shelf.today, value: TodaysDate.spoken(), isWanted: blank?.date != nil)
    ]
    things += person.signatures.enumerated().map { index, signature in
      SavedThing(
        id: Self.signature + signature.id.uuidString, kind: .signature(signature.strokes),
        name: words.signature.keptName(index + 1), value: "", isWanted: blank?.kind == .signature)
    }
    for kind in DetailKind.saved {
      // Parts of a name are offered where they are asked for, and would only be in the way otherwise.
      let values = blank?.detail == kind ? person.values(for: kind) : person.every[kind] ?? []
      things += values.filter { !$0.isEmpty }.map { value in
        SavedThing(
          id: "\(kind.rawValue) \(value)", kind: .detail, name: kind.name, value: value, isWanted: blank?.detail == kind
        )
      }
    }
    things += Words.current.shelf.stampWords.map { word in
      SavedThing(id: Self.stamp + word, kind: .stamp, name: words.shelf.stamps, value: word)
    }
    return things
  }

  /// It was pressed. It goes where the person is typing, or else waits for a click on the page.
  func takeSaved(_ id: SavedThing.ID) {
    guard let thing = savedThings.first(where: { $0.id == id }) else { return }
    if carried == id { return thinkBetterOfCarried() }
    if case .signature = thing.kind {
      guard let name = signature(of: id) else { return }
      if let place = activeBlank, blank(at: place)?.kind == .signature { return sign(.blank(place), taking: name) }
    }
    if let typing, !thing.isSignature, thing.kind != .stamp {
      switch typing.target {
      case .blank(let place):
        if let value = value(of: thing, in: place) {
          // What has no room there leaves them where they are.
          guard write(value, in: place) else { return }
          remember(thing)
          if goingThrough != nil { goToNextStop(after: stop(at: place)) } else if !goToNextWaiting() { endTyping() }
          return
        }
      case .text:
        desk?.insert(thing.value)
        return
      }
    }
    endTyping()
    select(nil)
    if carried == nil { toolBeforeCarrying = tool }
    tool = nil
    askForBlanks()
    carried = id
    // Only now, because it is put down together with Sign.
    if let name = signature(of: id) { take(name) }
    if thing.kind == .stamp { stampWord = thing.value }
    // The toolbar says it of what it has itself, and a message would lie over the page where it is to go.
    if thing.kind == .stamp || thing.kind == .today {
      unsay(Self.carrying)
    } else {
      // With the two that are tools the toolbar says so.
      if ![.today, .stamp].contains(thing.kind) { say(Words.current.shelf.whereToPut, id: Self.carrying) }
    }
    desk?.handChanged()
  }

  /// Nothing is put anywhere, and everything is as it was before.
  func thinkBetterOfCarried() {
    tool = toolBeforeCarrying
    putAwayCarried()
  }

  /// Whether what is carried could go into a blank, so that it is seen where that is.
  func takesCarried(_ blank: FormBlank) -> Bool {
    guard let carried, blank.kind != .tick, !carried.hasPrefix(Self.stamp) else { return false }
    return carried.hasPrefix(Self.signature) == (blank.kind == .signature)
  }

  func putAwayCarried() {
    guard carried != nil else { return }
    (carried, takenSignature) = (nil, nil)
    unsay(Self.carrying)
    desk?.handChanged()
  }
  private static let carrying = "carrying"

  /// Puts it down where someone clicked or let go of it. On a blank it fills it, and anywhere else it stands there as a
  /// text or a signature of its own.
  ///
  /// - Returns: Whether anything was put there.
  @discardableResult
  func putDown(_ id: SavedThing.ID, at point: CGPoint, on page: Page) -> Bool {
    let wasCarried = carried == id
    putAwayCarried()
    // What was in hand before it was taken comes back.
    defer {
      if wasCarried, tool != toolBeforeCarrying, typing == nil {
        tool = toolBeforeCarrying
        desk?.handChanged()
      }
    }
    guard let thing = savedThings.first(where: { $0.id == id }) else { return false }
    let place = thing.kind == .stamp ? nil : blankPlace(at: point, on: page, for: thing)
    if case .signature = thing.kind {
      guard let name = signature(of: id) else { return false }
      let point = SignPlace.point(CGPoint(x: point.x - 60, y: point.y - 12), page: page.id)
      sign(place.map(SignPlace.blank) ?? point, taking: name)
      return true
    }
    if thing.kind == .stamp {
      endTyping()
      addSelected(Self.stampMark(thing.value, at: point, on: page), to: page.id)
      return true
    }
    if let place, let value = value(of: thing, in: place) {
      blanksAreAsked = true
      tool = .fill
      let isWritten = write(value, in: place)
      if isWritten { remember(thing) }
      desk?.handChanged()
      return isWritten
    }
    let text = thing.kind == .today ? today(near: point, on: page) : thing.value
    remember(thing)
    endTyping()
    addSelected(textMark(text, beside: point, on: page), to: page.id)
    return true
  }

  private static func stampMark(_ word: String, at point: CGPoint, on page: Page) -> Mark {
    let stamp = Stamp.usual(word, at: point)
    // All of it lies on the paper, also if it was let go of at the edge.
    let x = min(max(stamp.rect.minX, 0), max(page.size.width - stamp.rect.width, 0)) - stamp.rect.minX
    let y = min(max(stamp.rect.minY, 0), max(page.size.height - stamp.rect.height, 0)) - stamp.rect.minY
    return Mark(.stamp(stamp), ink: .pencil).moved(by: x, y)
  }

  /// What a click at a point would put there of what is carried, in its real size. Nil if nothing is.
  func carriedMark(at point: CGPoint, on page: Page) -> Mark? {
    guard let carried, let thing = savedThings.first(where: { $0.id == carried }) else { return nil }
    if thing.kind == .stamp { return Self.stampMark(thing.value, at: point, on: page) }
    if case .signature = thing.kind {
      let stored = person.signatures.first { $0.id == signature(of: carried) }
      return stored.flatMap { Signature($0) }.map {
        .signature($0, on: CGPoint(x: point.x - 60, y: point.y - 12), height: 40, width: 180)
      }
    }
    if let place = blankPlace(at: point, on: page, for: thing), let blank = blank(at: place),
      let value = value(of: thing, in: place)
    {
      let set = engines.forms.placement(of: value, in: blank, on: page)
      return set.place.map {
        Mark(.answer(Answer(value, place: $0, area: set.area ?? blank.area, blank: blank.id, look: blank.look)))
      }
    }
    return textMark(thing.kind == .today ? today(near: point, on: page) : thing.value, beside: point, on: page)
  }

  /// It may have to go a little further, so it is selected, and one drag moves it.
  private func addSelected(_ mark: Mark, to page: Page.ID) {
    if change({ try $0.add(mark, to: page) }) { select(mark.id) }
  }

  /// Puts what is carried into a blank, as a click on it does, for those who have no pointer. Returns false if nothing
  /// is carried.
  @discardableResult
  func putDownCarried(in place: BlankPlace) -> Bool {
    guard let carried, let blank = blank(at: place), let page = page(place.page) else { return false }
    return putDown(carried, at: CGPoint(x: blank.area.midX, y: blank.area.midY), on: page)
  }

  /// Return puts it into the blank in hand, and goes on to what waits next. If there is no room for it, it stays there.
  /// Returns false if nothing is carried.
  func putDownInHand() -> Bool {
    guard carried != nil, let place = activeBlank else { return false }
    guard putDownCarried(in: place), activeBlank == place, typing != nil else { return true }
    if goingThrough != nil { goToNextStop(after: stop(at: place)) } else if !goToNextWaiting() { endTyping() }
    return true
  }

  /// The blank under a point that takes it, also one that isn't shown.
  func blankPlace(at point: CGPoint, on page: Page, for thing: SavedThing) -> BlankPlace? {
    let ignored = blankChanges.ignored[page.id] ?? []
    let all = (blanks[page.id] ?? []).filter { !ignored.contains($0.id) } + (blankChanges.added[page.id] ?? [])
    if case .signature = thing.kind {
      return all.lineToSign(near: point).map { BlankPlace(page: page.id, blank: $0.id) }
    }
    return all.filter { blank in
      blank.area.insetBy(dx: -4, dy: -6).contains(point) && blank.kind != .tick && blank.kind != .signature
    }.min { $0.area.width * $0.area.height < $1.area.width * $1.area.height }
      .map { BlankPlace(page: page.id, blank: $0.id) }
  }

  private func signature(of id: SavedThing.ID) -> StoredSignature.ID? {
    person.signatures.first { Self.signature + $0.id.uuidString == id }?.id
  }

  /// It is the one in hand now, and whoever took it means this one.
  func take(_ signature: StoredSignature.ID) {
    person.prefer(signature)
    takenSignature = signature
  }

  private func value(of thing: SavedThing, in place: BlankPlace) -> String? {
    guard let blank = blanks[place.page]?.first(where: { $0.id == place.blank }) ?? blank(at: place) else { return nil }
    guard thing.kind == .today else { return thing.value }
    return today(in: blank, at: place)
  }

  /// The way the words beside it ask for a date, such as *YYYY-MM-DD*, or else with the name of the month.
  private func today(near point: CGPoint, on page: Page) -> String {
    let near = CGRect(x: point.x - 230, y: point.y - 22, width: 320, height: 58)
    let all = texts.words(on: page)
    let words = all.filter { $0.area.intersects(near) }.map(\.text).joined(separator: " ")
    var blank = FormBlank(id: "", kind: .line, area: near, name: "")
    blank.date = DateAsked(label: "", printed: words)
    blank.date?.language = PaperLanguage.of(all, on: page)
    return TodaysDate.ways(toFill: blank).first ?? TodaysDate.spoken()
  }

  /// The one used last comes first the next time.
  private func remember(_ thing: SavedThing) {
    guard thing.kind == .detail,
      let kind = DetailKind.saved.first(where: { thing.id == "\($0.rawValue) \(thing.value)" })
    else { return }
    person.prefer(thing.value, as: kind)
  }
}

extension DetailKind {
  /// Those that are kept, in the order people write them.
  static let saved: [DetailKind] = [
    .name, .givenName, .familyName, .address, .city, .postcode, .phone, .email, .birthDate,
  ]

  var name: String {
    let words = Words.current.details
    return switch self {
    case .name: words.name
    case .givenName: words.givenName
    case .familyName: words.familyName
    case .address, .cityAndPostcode: words.address
    case .city: words.city
    case .postcode: words.postcode
    case .phone: words.phone
    case .email: words.email
    case .birthDate: words.birthDate
    }
  }
}
