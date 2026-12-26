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
  ///
  /// - Parameter runsUp: Their line runs up or down the page, so that the tails are at its sides. More room at both ends of
  ///   it would cover the words beside them.
  static func over(_ words: CGRect, text: String?, runsUp: Bool = false) -> Cover {
    let area =
      runsUp
      ? words.insetBy(dx: -max(words.width * 0.08, 1), dy: -1) : words.insetBy(dx: -1, dy: -max(words.height * 0.08, 1))
    return Cover(area: area, text: text)
  }
}

/// The same as something that was blacked out, where it can still be read.
struct SameElsewhere {
  /// What its message is called.
  static let id = "elsewhere"
  struct Place {
    let place: FoundPlace
    /// What it is called: the name as it was covered, also if it stands there in the other order.
    let text: String
    /// What stands there, if that is only a part of it.
    let part: String?
    /// How its page looked when it was read.
    let look: Page.Look
    /// It was black the last time that this could be said, which is as long as the page looks like that.
    fileprivate(set) var isCovered = false
  }

  /// What was covered, and the black areas over it.
  let text: String
  let marks: Set<Mark.ID>
  fileprivate(set) var places: [Place]
  /// Its message was closed. The last look still says it, and whoever goes back from there is asked
  /// again.
  var isDeclined = false

  /// What a page was like when it was looked at for the offers. Other words may stand on it, or in other places, as soon as
  /// one of these is different.
  struct Seen: Equatable {
    let look: Page.Look
    let typed: [Mark]

    init(_ page: Page) { (look, typed) = (page.look, page.marks.filter(\.isTyped)) }
  }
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
          let areas = text.wordAreas(of: text.wholeWords(around: letters), except: page.blackAreas)
            .map { WordRange.whole($0, in: words) }
          let covers = areas.map { area in
            let letters = words.filter { area.hidesPart(of: $0.area) }.compactMap(\.letters)
            return Cover(
              area: WordRange.black(over: area, letters: letters), text: WordRange.text(under: area, in: words))
          }
          return (page.id, covers)
        })
    }
  }

  /// Covers it with the colour of the paper around it. It is gone from the copy as if it were black, but nobody looks
  /// for the same elsewhere, because it isn't a secret.
  private func whiteOut(_ parts: [(page: Page.ID, covers: [Cover])]) {
    let gesture = Packet.Gesture()
    change { packet in
      for (id, covers) in parts {
        guard let page = packet.page(id) else { continue }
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
        if let page = packet.page(page) { texts.forgetFailure(on: page) }
        for cover in covers {
          if let mark = try black(cover, on: page, in: &packet, during: gesture) {
            made.insert(mark)
          }
        }
      }
      // On a page whose words are still being read they are looked at once they are there.
      let blind = made.filter { packet.page(with: $0)?[$0]?.blackout?.text == nil }
      try lookUnder(Array(blind), in: &packet, during: gesture)
    }
    guard isDone, !made.isEmpty else { return }
    offerTheSameElsewhere(as: made)
  }

  /// Covers one area, unless it is black already. Black areas that it covers as well make way for
  /// it, so that putting it back uncovers everything under it.
  private func black(
    _ cover: Cover, reason: String? = nil, on id: Page.ID, in packet: inout Packet,
    during gesture: Packet.Gesture
  ) throws -> Mark.ID? {
    guard let page = packet.page(id) else { return nil }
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
    _ marks: [Mark.ID], in packet: inout Packet, during gesture: Packet.Gesture, before known: [Mark.ID: String] = [:]
  ) throws {
    for id in marks {
      guard let page = packet.page(with: id), var mark = page[id], var blackout = mark.blackout
      else { continue }
      // What was cropped off can only be read on the whole page, as it is for every copy.
      let sheet = CGRect(origin: .zero, size: page.size).insetBy(dx: -2, dy: -2)
      let isBeyond = page.isTrimmed && !sheet.contains(blackout.area)
      let isRead = !isBeyond && texts.isRead(page)
      let isBeingRead = !isRead && !isBeyond && !texts.couldNotRead(page)
      if isBeingRead { texts.read(page) }
      // Until then it says nothing, and never what it covered elsewhere. `learnWhatIsCovered` says it once it is there.
      let text =
        isRead
        ? WordRange.text(
          under: blackout.area, with: page.blackoutAreas, in: texts.words(on: page).inOrder) : nil
      let before = blackout.text ?? known[id] ?? ""
      // Over other words it is no longer what it was found as.
      let isOther = before.withoutLoosePunctuation != (text ?? "").withoutLoosePunctuation
      let isEmpty = text == nil && page.typed(under: blackout).isEmpty
      if blackout.kind != nil, isBeingRead || isRead && (isOther || isEmpty) { blackout.reason = nil }
      // Empty is something else than nothing: somebody has looked, and only what was typed there is under it, or nothing.
      blackout.text = isRead ? text ?? "" : nil
      mark.kind = .blackout(blackout)
      try packet.replace(mark, during: gesture)
    }
  }

  /// What some black areas say now, before they are changed.
  func said(under marks: [Mark.ID]) -> [Mark.ID: String] {
    marks.reduce(into: [:]) { $0[$1] = packet.page(with: $1)?[$1]?.blackout?.text }
  }

  /// Writes down what is printed under black that says nothing yet, on every page whose words are known by now. However it
  /// came there: it was drawn before its page was read, brought along or back, undone, or done again.
  ///
  /// Nobody did anything with that. So it is no step for undo, whatever is held in the hand stays there, nothing is saved
  /// or sent because of it, and no copy is made again. No page is read for it either.
  ///
  /// - Returns: The pages that have such black.
  func learnWhatIsCovered() -> PageChanges {
    var texts: [Mark.ID: String] = [:]
    for page in packet.pagesWithBlind where self.texts.isRead(page) {
      let words = self.texts.words(on: page).inOrder
      let black = page.blackoutAreas
      for mark in page.blind { texts[mark.id] = WordRange.text(under: mark.frame, with: black, in: words) ?? "" }
    }
    guard !texts.isEmpty else { return PageChanges() }
    return learn { $0.learn(texts) }
  }

  /// Looks once more under the black that lies beside some that was drawn, moved, taken away or brought back. Three thin
  /// bars over one line hide it together, and without one of them they may not. It is no step either.
  ///
  /// - Parameter pages: Those that were changed. What is known of them still says where their black was before.
  func lookBesideBlack(on pages: Set<Page.ID>) -> PageChanges {
    var texts: [Mark.ID: String?] = [:]
    for id in pages {
      guard let before = known[id]?.black, !before.isEmpty, let page = packet.page(id) else { continue }
      let marks = page.marks.compactMap { mark in mark.blackout.map { (id: mark.id, area: $0.area, text: $0.text) } }
      let now = Dictionary(marks.map { ($0.id, $0.area) }, uniquingKeysWith: { $1 })
      guard now != before else { continue }
      let gone = before.filter { now[$0.key] != $0.value }.map(\.value)
      let new = now.filter { before[$0.key] != $0.value }.map(\.value)
      let words = self.texts.isRead(page) ? self.texts.words(on: page).inOrder : nil
      for mark in marks where mark.text != nil && before[mark.id] == mark.area {
        let hasGone = gone.contains { $0.mayHideWords(with: mark.area) }
        guard hasGone || new.contains(where: { $0.mayHideWords(with: mark.area) }) else { continue }
        if let words {
          let said = WordRange.text(under: mark.area, with: Array(before.values), in: words)
          let says = WordRange.text(under: mark.area, with: Array(now.values), in: words)
          if said != says { texts[mark.id] = .some(says ?? "") }
        } else if hasGone || mark.text == "" {
          // Nobody can tell here, so it says nothing until its page was read. A large step can be about thousands of them,
          // and those are read once somebody comes there. A copy reads them for itself.
          texts[mark.id] = .some(nil)
          if pages.count <= 20, !self.texts.couldNotRead(page) { self.texts.read(page) }
        }
      }
    }
    guard !texts.isEmpty else { return PageChanges() }
    return learn { $0.learnAnew(texts) }
  }

  /// The same with what was read on the way to a copy.
  func learn(from hidden: Hidden) {
    let changes = learn { $0.learn(from: hidden) }
    if !changes.isEmpty { showChange(changes, moves: false) }
  }

  // MARK: The same elsewhere

  /// It looks in the same way as the last look does, so both find the same places.
  private func offerTheSameElsewhere(as marks: Set<Mark.ID>) {
    let pages = packet.pages
    Task { [engines, packet, weak self] in
      guard let hidden = try? await engines.pages.hidden(in: packet, leaving: pages, under: marks) else { return }
      self?.offer(Self.elsewhere(hidden.words.map(\.text), in: hidden, on: pages), seenOn: pages)
    }
  }

  /// The pages that are different from what they were when somebody looked at them, or that nobody has looked at.
  private var pagesToLookAt: [Page] { packet.pages.filter { offerSeen[$0.id] != SameElsewhere.Seen($0) } }

  /// An offer means every place that is there when it is taken. So what was turned, cropped, written on or added since then
  /// is looked at once more, and until that is done it counts with what was there before.
  private func lookAgain(at pages: [Page]) {
    let marks = offers.filter { !$0.isDeclined && isBlack($0) }.reduce(into: Set()) { $0.formUnion($1.marks) }
    offerLook?.cancel()
    offerLook = Task { [engines, packet, weak self] in
      let hidden = try? await engines.pages.hidden(in: packet, leaving: pages, under: marks)
      guard !Task.isCancelled, let self else { return }
      offerLook = nil
      take(hidden.map { Self.elsewhere($0.words.map(\.text), in: $0, on: pages) } ?? [], foundOn: pages)
    }
  }

  /// What was found on some pages takes the place of all that was known of them.
  private func take(_ found: [SameElsewhere], foundOn pages: [Page]) {
    followAnswer()
    let ids = Set(pages.map(\.id))
    for page in pages { offerSeen[page.id] = SameElsewhere.Seen(page) }
    for index in offers.indices {
      let offer = offers[index]
      offers[index].places.removeAll { ids.contains($0.place.page) }
      let new = found.first { $0.text == offer.text && !$0.marks.isDisjoint(with: offer.marks) }
      offers[index].places += new?.places ?? []
    }
    // Something else happened to them meanwhile.
    if offerPressed != nil || pages.contains(where: { page($0.id)?.look != $0.look }) {
      let left = pagesToLookAt
      if !left.isEmpty { return lookAgain(at: left) }
    }
    guard let before = offerPressed else { return updateOffer() }
    offerPressed = nil
    // Never fewer than it said without a word: then it says how many there are, and is pressed for those.
    if offered.count < before { sayOffer() } else { coverAll() }
  }

  /// Where some words are written, for offering to cover them there.
  private static func elsewhere(_ texts: [String], in hidden: Hidden, on pages: [Page]) -> [SameElsewhere] {
    let places = pages.flatMap { page -> [(place: MarginCore.LastLook.Place, offer: SameElsewhere.Place)] in
      let look = page.look
      return hidden.places(on: [page]).withoutPartsOfOthers.map { found in
        // What was typed there is known from itself.
        let mark = page.typed.first { $0.words.contains { $0.area == found.areas.first } }?.mark
        let said = found.said.withoutLoosePunctuation
        let place = FoundPlace(page: page.id, areas: found.areas.joinedOnLines, text: said, mark: mark)
        return (
          found,
          SameElsewhere.Place(
            place: place, text: found.text, part: found.isWhole ? nil : said, look: look,
            isCovered: place.isHidden(under: page.blackAreas))
        )
      }
    }
    guard !places.isEmpty else { return [] }
    return texts.map { text in
      SameElsewhere(
        text: text, marks: hidden.black(over: text),
        places: places.filter { $0.place.text == text }.map(\.offer))
    }
  }

  /// The places that can still be read. Those on a page that looks different by now are somewhere else on it, which is
  /// being found out.
  private func open(_ places: [SameElsewhere.Place]) -> [SameElsewhere.Place] {
    places.filter { offered in
      guard let page = page(offered.place.page) else { return false }
      guard page.look == offered.look else { return offerLook != nil && !offered.isCovered }
      return !offered.place.isHidden(under: page.blackAreas)
    }
  }

  /// Whether something is still blacked out that an offer is about. What was cut off with its black is still meant to
  /// be hidden, and so is what is black on a page that is held back.
  private func isBlack(_ offer: SameElsewhere) -> Bool { offer.marks.contains(where: packet.keeps) }

  /// Everything there is an offer for, and what it is called. The same can be found as a name, as a part of a longer text
  /// and as an address, and places that lie on each other are one.
  private var offered: [(place: FoundPlace, says: [SameElsewhere.Place])] {
    var all: [(place: FoundPlace, says: [SameElsewhere.Place])] = []
    var byPage: [Page.ID: [Int]] = [:]
    for offered in offers.filter({ !$0.isDeclined && isBlack($0) }).flatMap({ open($0.places) }) {
      let page = offered.place.page
      if let index = byPage[page]?.first(where: { all[$0].place.lies(on: offered.place) }) {
        all[index].place.take(offered.place)
        all[index].says.append(offered)
      } else {
        byPage[page, default: []].append(all.count)
        all.append((offered.place, [offered]))
      }
    }
    return all
  }

  /// What the offer says now, with the pages called by the numbers they have now. Nil if there is
  /// nothing left to cover, or nothing that it would be the same as.
  private var sayingOfTheOffer: (title: String, detail: String, button: String)? {
    let open = offered
    guard let first = open.first, let number = packet.index(of: first.place.page) else { return nil }
    let words = Words.current.elsewhere
    let says = open.flatMap(\.says)
    // Each thing that was covered, by its name, or by the part of it that is left.
    let names = Dictionary(grouping: says, by: \.text).map { text, places in
      places.contains { $0.part == nil } ? text : Self.onlyOne(of: Set(places.compactMap(\.part))) ?? text
    }
    let things = Self.different(Set(names))
    return (
      open.count == 1 ? words.onPage(things, number + 1) : words.inPlaces(things, open.count),
      words.wouldStay(things.count), open.count == 1 ? words.blackOutThere : words.blackOutAll
    )
  }

  /// What some words are about, if that is one thing.
  static func onlyOne(of texts: Set<String>) -> String? {
    let all = different(texts)
    return all.count == 1 ? all.first : nil
  }

  /// The things that some words are about, the longest first. A name in a longer text that says it as well isn't another one.
  static func different(_ texts: Set<String>) -> [String] {
    let all = Set(texts.map(\.withoutLoosePunctuation))
    return all.filter { text in !all.contains { $0 != text && $0.contains(text) } }
      .sorted { ($1.count, $0) < ($0.count, $1) }
  }

  private func offer(_ all: [SameElsewhere], seenOn pages: [Page]) {
    // Whatever happened to a page since then, its places count until it was looked at again.
    let new = all.filter { isBlack($0) && !$0.places.isEmpty }
    guard !new.isEmpty else { return }
    followAnswer()
    offers += new
    note(pages)
    let left = pagesToLookAt
    if !left.isEmpty { lookAgain(at: left) }
    guard new.contains(where: { !open($0.places).isEmpty }) else { return updateOffer() }
    sayOffer()
  }

  /// These were looked at. What was known of one before stays: if it was another then, the earlier offers don't know it yet.
  private func note(_ pages: [Page]) {
    for page in pages where offerSeen[page.id] == nil { offerSeen[page.id] = SameElsewhere.Seen(page) }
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
    guard !isSaid(SameElsewhere.id), offerPressed == nil else { return }
    for index in offers.indices { offers[index].isDeclined = true }
  }

  /// The message goes when its reason is gone.
  func updateOffer() {
    guard !offers.isEmpty else { return }
    followAnswer()
    for index in offers.indices {
      for (place, offered) in offers[index].places.enumerated() {
        guard let page = page(offered.place.page), page.look == offered.look else { continue }
        let isCovered = offered.place.isHidden(under: page.blackAreas)
        if isCovered != offered.isCovered { offers[index].places[place].isCovered = isCovered }
      }
    }
    if offers.contains(where: { !$0.isDeclined && isBlack($0) }) {
      let left = packet.pages.filter { offerSeen[$0.id]?.look != $0.look }
      if !left.isEmpty { lookAgain(at: left) }
    }
    offers.removeAll { !isBlack($0) || open($0.places).isEmpty }
    if offers.isEmpty { offerSeen = [:] }
    // It was pressed. What it says then depends on what is found.
    guard offerPressed == nil else { return }
    if let words = sayingOfTheOffer {
      _ = resay(SameElsewhere.id, words.title, words.detail, button: words.button)
    } else {
      unsay(SameElsewhere.id)
    }
  }

  /// Someone went back from a last look that says what is still written somewhere. All of that is offered
  /// again, whatever became of it before, also if it was never offered in this window.
  func offerAgain(after copy: CheckedCopy) {
    let left = Set(copy.stillSays.map(\.text))
    guard !left.isEmpty else { return }
    for index in offers.indices { offers[index].isDeclined = false }
    // Also what is black on a page that isn't in this copy.
    let known = offered.map(\.place)
    offers += Self.elsewhere(left.sorted(), in: copy.hidden, on: copy.pages).filter { offer in
      open(offer.places).contains { new in !known.contains { $0.holds(new.place) } }
    }
    note(copy.pages)
    let toLookAt = pagesToLookAt
    if !toLookAt.isEmpty { lookAgain(at: toLookAt) }
    sayOffer()
  }

  /// What a last look has found that can still be read, and that can be covered from here.
  func placesToCover(in copy: CheckedCopy) -> [FoundPlace] {
    let left = Set(copy.stillSays.map(\.text))
    guard !left.isEmpty else { return [] }
    var all: [FoundPlace] = []
    for place in Self.elsewhere(left.sorted(), in: copy.hidden, on: copy.pages).flatMap({ open($0.places) }) {
      // The same can be found as a name and as a part of a longer text.
      if let index = all.firstIndex(where: { $0.lies(on: place.place) }) {
        all[index].take(place.place)
      } else {
        all.append(place.place)
      }
    }
    return all
  }

  /// Blacks out what the last look says can still be read, and nothing else, as one step for undo. Returns false if
  /// nothing could be done, which is said in the window.
  func blackOutThereToo(in copy: CheckedCopy) -> Bool { cover(placesToCover(in: copy)) }

  // MARK: What no copy can have

  /// Says at once that there can be no copy with something blacked out, and takes it back when there
  /// can.
  func followLimits() {
    // Without anything black there is none, and that needn't be looked for.
    let now = known.totals.blackouts == 0 ? nil : Export.problem(with: packet.pages)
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
    let left = pagesToLookAt
    guard !left.isEmpty || offerLook != nil else { return coverAll() }
    offerPressed = offered.count
    lookAgain(at: left)
  }

  /// Returns when everything is covered that somebody has pressed for. Nothing may leave before that.
  func offerIsTaken() async { while offerPressed != nil, let offerLook { await offerLook.value } }

  private func coverAll() { cover(offered.map(\.place)) }

  @discardableResult
  private func cover(_ places: [FoundPlace]) -> Bool {
    guard !places.isEmpty else { return false }
    let gesture = Packet.Gesture()
    return change { packet in
      var made: [Mark.ID] = []
      for place in places {
        for area in place.areas {
          let cover = Cover.over(area, text: place.mark == nil ? place.text : nil)
          let mark = try black(
            cover, reason: "The same as elsewhere", on: place.page, in: &packet, during: gesture)
          // What was typed is known from itself, also when it is changed.
          if let mark, place.mark != nil { made.append(mark) }
        }
      }
      try lookUnder(made, in: &packet, during: gesture)
    }
  }
}

extension FoundPlace {
  /// Whether both say the same thing on the page, or a part of it.
  fileprivate func lies(on other: FoundPlace) -> Bool {
    page == other.page
      && areas.contains { area in other.areas.contains { area.hidesPart(of: $0) || $0.hidesPart(of: area) } }
  }

  /// Becomes as large as both of them.
  fileprivate mutating func take(_ other: FoundPlace) {
    guard !holds(other) else { return }
    if other.holds(self) {
      self = other
      return
    }
    for area in other.areas {
      if let index = areas.firstIndex(where: { $0.hidesPart(of: area) || area.hidesPart(of: $0) }) {
        areas[index] = areas[index].union(area)
      } else {
        areas.append(area)
      }
    }
  }
}

extension [CGRect] {
  /// One area for the words that stand together on a line, so that the space between them is covered too.
  fileprivate var joinedOnLines: [CGRect] {
    reduce(into: []) { lines, word in
      guard let last = lines.last, last.stands(beside: word) else { return lines.append(word) }
      lines[lines.count - 1] = last.union(word)
    }
  }
}

extension CGRect {
  /// Whether two black areas can lie on the same word: over each other, with no more between them than a large letter is
  /// high, or the same beside each other on a page that lies on its side.
  fileprivate func mayHideWords(with other: CGRect) -> Bool {
    let (across, up) = (min(maxX, other.maxX) - max(minX, other.minX), min(maxY, other.maxY) - max(minY, other.minY))
    return min(across, up) > -40 && max(across, up) > 0
  }

  /// Whether another word follows on the same line, also on a page where lines run up or down. A large first letter and what
  /// follows it don't, because one area over both would cover the lines beside the letter.
  fileprivate func stands(beside other: CGRect) -> Bool {
    let (low, high) = (min(width, height), min(other.width, other.height))
    guard max(low, high) < min(low, high) * 1.8 else { return false }
    let (across, up) = (min(maxX, other.maxX) - max(minX, other.minX), min(maxY, other.maxY) - max(minY, other.minY))
    let isLevel = up >= min(height, other.height) / 2 && -across <= max(height, other.height) * 1.5
    let isUpright =
      across >= min(width, other.width) / 2 && -up <= max(width, other.width) * 1.5 && height > width
      && other.height > other.width
    return isLevel || isUpright
  }

  /// Whether all of another area lies in this one. Only what arithmetic leaves over may stick out:
  /// nothing that was black may be seen again because of this.
  func holds(_ other: CGRect) -> Bool { insetBy(dx: -0.01, dy: -0.01).contains(other) }
}
