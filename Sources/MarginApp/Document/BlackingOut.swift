import CoreGraphics
import Foundation
import MarginCore
import MarginUI

/// A part of a page that will be left out of the copy.
public struct Cover: Equatable, Sendable {
  public var area: CGRect
  /// The words under it, if they are known.
  public var text: String?

  public init(area: CGRect, text: String? = nil) {
    self.area = area
    self.text = text
  }

  /// All of some words, with a little room. What a PDF says about the height of its letters is often
  /// a hair too low, and then the tail of a *p* would look out from under the black.
  static func over(_ words: CGRect, text: String?) -> Cover {
    Cover(area: words.insetBy(dx: -1, dy: -max(words.height * 0.08, 1)), text: text)
  }
}

/// The same as something that was blacked out, where it can still be read.
struct SameElsewhere {
  /// What its message is called.
  static let id = "elsewhere"
  /// The black areas that it is about.
  let marks: Set<Mark.ID>
  /// How each page looked when it was read.
  let places: [(place: FoundPlace, look: Page.Look)]
  /// Its message was closed. The last look still says it, and whoever goes back from there is asked
  /// again.
  var isDeclined = false
}

extension DocumentModel {
  /// Blacks out what was chosen, as one step, and looks whether the same is written elsewhere.
  public func blackOut(_ covers: [Cover], on page: Page.ID) { blackOut([(page, covers)]) }

  /// The words that are selected, for someone who chose them first and then the tool.
  func blackOutSelectedWords() {
    withSelectedWords { [weak self] parts in
      guard let self else { return }
      self.blackOut(
        parts.map { page, text, letters in
          let words = page.words(among: self.texts.words(on: page))
          let areas = text.areas(of: text.wholeWords(around: letters), except: page.blackAreas)
            .map { WordRange.whole($0, in: words) }
          return (page.id, areas.map { .over($0, text: WordRange.text(under: $0, in: words)) })
        })
    }
  }

  /// Covers it with the colour of the paper around it. It is gone from the copy as if it were black, but nobody looks
  /// for the same elsewhere, because it isn't a secret.
  private func whiteOut(_ parts: [(page: Page.ID, covers: [Cover])]) {
    let gesture = Packet.Gesture()
    change { packet in
      for (id, covers) in parts {
        guard let page = packet.pages.first(where: { $0.id == id }) else { continue }
        for cover in covers {
          let mark = Mark.whiteOut(cover.area, paper: page.paperColour(around: cover.area))
          try packet.add(mark, to: id, during: gesture)
        }
      }
    }
  }

  private func blackOut(_ parts: [(page: Page.ID, covers: [Cover])]) {
    if inHand.cover == .paper { return whiteOut(parts) }
    let gesture = Packet.Gesture()
    var made: Set<Mark.ID> = []
    let isDone = change { packet in
      for (page, covers) in parts {
        // Whoever covers something on a page that couldn't be read has it read once more.
        if let page = packet.pages.first(where: { $0.id == page }) { texts.forgetFailure(on: page) }
        for cover in covers {
          if let mark = try black(cover, on: page, in: &packet, during: gesture) {
            made.insert(mark)
          }
        }
      }
      // On a page whose words are still being read they are looked at once they are there.
      let blind = made.filter { id in
        guard let page = packet.page(with: id) else { return false }
        return page[id]?.blackout?.text == nil && texts.text(on: page) == nil
      }
      unreadAndNew.formUnion(blind)
      try lookUnder(Array(blind), in: &packet, during: gesture)
    }
    guard isDone, !made.isEmpty else { return }
    offerTheSameElsewhere(parts.flatMap(\.covers).compactMap(\.text), typed: typed(under: made), as: made)
  }

  /// What was typed here, and lies under some black areas now.
  private func typed(under marks: Set<Mark.ID>) -> [String] {
    marks.compactMap { id in packet.page(with: id).flatMap { page in page[id]?.blackout.map { (page, $0) } } }
      .flatMap { page, blackout in page.typed(under: blackout) }
  }

  /// Covers one area, unless it is black already. Black areas that it covers as well make way for
  /// it, so that putting it back uncovers everything under it.
  private func black(
    _ cover: Cover, reason: String? = nil, on id: Page.ID, in packet: inout Packet,
    during gesture: Packet.Gesture
  ) throws -> Mark.ID? {
    guard let page = packet.pages.first(where: { $0.id == id }) else { return nil }
    let black = page.marks.filter(\.isBlackout)
    guard !black.contains(where: { $0.frame.holds(cover.area) }) else { return nil }
    let mark = Mark.blackout(cover.area, text: cover.text, reason: reason)
    try packet.add(mark, to: id, during: gesture)
    let under = black.filter { cover.area.holds($0.frame) }.map(\.id)
    if !under.isEmpty { packet.delete(marks: under, during: gesture) }
    return mark.id
  }

  /// Says what is printed under black areas where they are now. A page that nobody has read yet is read
  /// first. What was typed there isn't written down: `Page.words(under:)` knows it as it is at any moment.
  func lookUnder(
    _ marks: [Mark.ID], in packet: inout Packet, during gesture: Packet.Gesture
  ) throws {
    for id in marks {
      guard let page = packet.page(with: id), var mark = page[id], var blackout = mark.blackout
      else { continue }
      guard texts.text(on: page) != nil else {
        unread[id] = gesture
        texts.read(page)
        continue
      }
      let text = WordRange.text(under: blackout.area, in: texts.words(on: page))
      // Over other words it is no longer what it was found as.
      let isOther = blackout.text?.withoutLoosePunctuation != text?.withoutLoosePunctuation
      if blackout.kind != nil, isOther || text == nil && page.typed(under: blackout).isEmpty { blackout.reason = nil }
      blackout.text = text
      mark.kind = .blackout(blackout)
      try packet.replace(mark, during: gesture)
    }
  }

  /// The words on a page are known now.
  func lookUnderUnread(on page: Page.ID) {
    let waiting = unread.filter { packet.page(with: $0.key)?.id == page }
    guard !waiting.isEmpty else { return }
    for id in waiting.keys { unread[id] = nil }
    change { packet in
      for (id, gesture) in waiting { try lookUnder([id], in: &packet, during: gesture) }
    }
    let new = unreadAndNew.intersection(waiting.keys)
    unreadAndNew.subtract(new)
    let words = packet.pages.first { $0.id == page }?.marks.filter { new.contains($0.id) }
      .compactMap { $0.blackout?.text }
    // What was typed there has been looked for already.
    if let words, !words.isEmpty { offerTheSameElsewhere(words, typed: [], as: new) }
  }

  // MARK: The same elsewhere

  /// - Parameters:
  ///   - printed: What was covered line by line. A name can begin on one and end on the next.
  ///   - typed: Each by itself, because it isn't a part of the line that it was typed on.
  private func offerTheSameElsewhere(_ printed: [String], typed: [String], as marks: Set<Mark.ID>) {
    var wanted = Telling.parts(of: printed.joined(separator: " "))
    wanted += typed.flatMap { Telling.parts(of: $0, isTyped: true) }.filter { [wanted] in !wanted.contains($0) }
    guard !wanted.isEmpty else { return }
    let pages = packet.pages
    let looks = Dictionary(uniqueKeysWithValues: pages.map { ($0.id, $0.look) })
    Task { [engines, weak self] in
      var found: [FoundPlace] = []
      // A number gives something away without the words beside it.
      for text in wanted {
        let more = (try? await engines.pages.places(sameAs: text, in: pages)) ?? []
        self?.remember(more, sameAs: text)
        found += more.filter { place in !found.contains { $0.holds(place) } }
      }
      self?.offer(found.compactMap { place in looks[place.page].map { (place, $0) } }, as: marks)
    }
  }

  /// The last look has to know about them, whatever the person decides.
  private func remember(_ found: [FoundPlace], sameAs text: String) {
    toldPlaces += found.compactMap { found in
      guard let page = page(found.page) else { return nil }
      return (.init(page: page.id, areas: found.areas, text: text), page.look)
    }
  }

  /// The places that can still be read, on pages that still look the way they did.
  private func open(_ places: [(place: FoundPlace, look: Page.Look)]) -> [FoundPlace] {
    places.filter { place, look in
      guard let page = page(place.page), page.look == look else { return false }
      return !place.isHidden(under: page.blackAreas)
    }.map(\.place)
  }

  /// Whether something is still blacked out that an offer is about. What was cut off with its black is still meant to
  /// be hidden, and so is what is black on a page that is held back.
  private func isBlack(_ offer: SameElsewhere) -> Bool {
    offer.marks.contains(where: packet.keeps)
      || heldPages.contains { page in (page.marks + page.cutOff).contains { offer.marks.contains($0.id) } }
  }

  /// Everything there is an offer for, each place once.
  private var offered: [FoundPlace] {
    offers.filter { !$0.isDeclined && isBlack($0) }.flatMap { open($0.places) }
      .reduce(into: []) { all, place in
        // One may be a part of another, and the same can be found word by word or as a whole line.
        guard !all.contains(where: { $0.holds(place) }) else { return }
        all.removeAll(where: place.holds)
        all.append(place)
      }
  }

  /// What the offer says now, with the pages called by the numbers they have now. Nil if there is
  /// nothing left to cover, or nothing that it would be the same as.
  private var sayingOfTheOffer: (title: String, detail: String, button: String)? {
    let open = offered
    guard let first = open.first, let number = packet.index(of: first.page) else { return nil }
    let words = Words.current.elsewhere
    let texts = Set(open.map(\.text.withoutLoosePunctuation))
    return (
      open.count == 1 ? words.onPage(number + 1) : words.inPlaces(open.count),
      words.wouldStay(texts.count == 1 ? texts.first : nil),
      open.count == 1 ? words.coverIt : words.coverThem
    )
  }

  private func offer(
    _ places: [(place: FoundPlace, look: Page.Look)], as marks: Set<Mark.ID>
  ) {
    let new = SameElsewhere(marks: marks, places: places)
    guard isBlack(new), !open(places).isEmpty else { return }
    followAnswer()
    offers.append(new)
    sayOffer()
  }

  /// One message is for all of them, however many things were covered.
  private func sayOffer() {
    guard let words = sayingOfTheOffer else { return }
    say(
      words.title, words.detail, kind: .problem, id: SameElsewhere.id, button: words.button, isDanger: true
    ) { [weak self] in self?.coverWhatIsOffered() }
  }

  /// A last look says where the same is written, and lies over everything else, so nobody could press the button of the
  /// offer. It is there again for whoever goes back.
  func letOfferWait() {
    var isLooking = false
    if case .lastLook = sheet { isLooking = true }
    let waiting = isLooking ? SameElsewhere.id : nil
    if messages.waiting != waiting { messages.waiting = waiting }
  }

  /// Someone who closed the message doesn't want to hear of the same again.
  private func followAnswer() {
    guard !isSaid(SameElsewhere.id) else { return }
    for index in offers.indices { offers[index].isDeclined = true }
  }

  /// The message goes when its reason is gone.
  func updateOffer() {
    guard !offers.isEmpty else { return }
    followAnswer()
    offers.removeAll { !isBlack($0) || open($0.places).isEmpty }
    if let words = sayingOfTheOffer {
      _ = resay(SameElsewhere.id, words.title, words.detail, button: words.button)
    } else {
      unsay(SameElsewhere.id)
    }
  }

  /// Someone went back from a last look that says what is still written somewhere. All of that is offered
  /// again, whatever became of it before, also if it was never offered in this window.
  func offerAgain(after copy: CheckedCopy) {
    let left = Set(copy.report.alsoWritten.map(\.text).filter(copy.hidden.tells))
    guard !left.isEmpty else { return }
    for index in offers.indices { offers[index].isDeclined = false }
    let pages = Dictionary(uniqueKeysWithValues: copy.pages.map { ($0.id, $0) })
    let found = copy.hidden.places(on: copy.pages)
    // Also what is black on a page that isn't in this copy.
    let new = left.sorted().map { text in
      let wanted = Set(MarginCore.LastLook.heldWords(in: [text]))
      return SameElsewhere(
        marks: copy.hidden.black(over: text),
        places: found.filter { wanted.contains($0.text) }.compactMap { found in
          pages[found.page].map { page in
            // What was typed there is known from itself.
            let mark = page.typed.first { $0.words.contains { $0.area == found.areas.first } }?.mark
            let text = found.text.withoutLoosePunctuation
            return (FoundPlace(page: page.id, areas: found.areas, text: text, mark: mark), page.look)
          }
        })
    }
    let known = offered
    offers += new.filter { offer in
      open(offer.places).contains { place in !known.contains { $0.holds(place) } }
    }
    sayOffer()
  }

  // MARK: What no copy can have

  /// Says at once that there can be no copy with something blacked out, and takes it back when there
  /// can.
  func followLimits() {
    let now = Export.problem(with: packet.pages)
    guard now != limit else { return }
    let before = limit
    limit = now
    let words = Words.current.look
    guard let now else { return unsay(Self.noBlackCopy) }
    if before == nil {
      say(words.cannotBeMade, now.localizedDescription, kind: .problem, id: Self.noBlackCopy, isDanger: true)
    } else {
      // The page may only have another number. Once it was closed it stays closed.
      _ = resay(Self.noBlackCopy, words.cannotBeMade, now.localizedDescription, button: nil)
    }
  }

  private static let noBlackCopy = "limit"

  private func coverWhatIsOffered() {
    let gesture = Packet.Gesture()
    let open = offered
    change { packet in
      for place in open {
        for area in place.areas {
          _ = try black(
            // What was typed is known from itself, also when it is changed.
            .over(area, text: place.mark == nil ? place.text : nil), reason: "The same as elsewhere", on: place.page,
            in: &packet, during: gesture)
        }
      }
    }
  }
}

extension CGRect {
  /// Whether all of another area lies in this one. Only what arithmetic leaves over may stick out:
  /// nothing that was black may be seen again because of this.
  func holds(_ other: CGRect) -> Bool { insetBy(dx: -0.01, dy: -0.01).contains(other) }

  /// Whether nothing of a word could be read under this. A PDF says that words are a good deal
  /// higher than their letters.
  func hides(_ word: CGRect) -> Bool {
    let part = intersection(word)
    return !part.isNull && part.width >= word.width * 0.9 && part.height >= word.height * 0.5
  }
}
