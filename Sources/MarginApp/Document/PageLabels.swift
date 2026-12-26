import CoreGraphics
import Foundation
import MarginCore
import MarginUI

// Page numbers and a watermark: chosen in the margin while the pages show them, and then one thing that follows the
// pages. See `MarginCore.PageLabels`.

/// What the pages say about numbers, before any are put on them.
struct LabelFacts: Equatable {
  /// A number that goes up from page to page is printed there already.
  var hasNumbers = false
  var hasScan = false
}

/// Where somebody was when the panel opened.
struct LabelsBegan {
  let page: Page.ID
  /// What was seen at the top, on that page.
  let top: CGPoint
  /// The places of the number that the paper has gone to.
  var seen: [String]?
  /// The paper has gone somewhere else by itself.
  var isAway = false
}

extension DocumentModel {
  /// Opens the panel in the margin: with the numbers or the watermark that are there, or else with what was chosen
  /// last time.
  func beginLabels(_ kind: LabelChoices.Kind) {
    guard sheet == nil else { return }
    leaveGrid()
    choose(nil)
    select(nil)
    labelsBegan = paper?.whereItIs.map { LabelsBegan(page: $0.page, top: $0.point) }
    marginRule.ask()
    let existing =
      switch kind {
      case .numbers: packet.labels.numbers.map(LabelChoices.init)
      case .watermark: packet.labels.watermark.map(LabelChoices.init)
      }
    var choices = existing ?? Settled.labels(kind) ?? LabelChoices(kind)
    // Those that are there stay where they are. New ones make room for what is printed.
    if existing == nil, kind == .numbers { choices.askedDistance = choices.distance }
    learnAboutLabels()
    labels = matched(choices)
    // Escape is Cancel, wherever the keyboard was.
    desk?.takeKeyboard()
  }

  /// What is typed into a field of the panel. The pages show it once typing pauses, since every change goes through
  /// all of them.
  func typeLabels(_ choices: LabelChoices) {
    guard labels != nil else { return }
    labelsWait = true
    defer { labelsWait = false }
    labels = choices
  }

  /// Shows what is chosen on the pages. Called whenever it changes.
  func showLabels() {
    showingLabels?.cancel()
    showingLabels = nil
    if labelsWait {
      showingLabels = Task { [weak self] in
        try? await Task.sleep(for: .milliseconds(150))
        if !Task.isCancelled { self?.showLabels() }
      }
      return
    }
    if let labels, case let fitting = matched(labels), fitting != labels {
      labelsAreMatched = true
      defer { labelsAreMatched = false }
      return self.labels = fitting
    }
    let trial = labels.map(tried)
    adjust { $0.trial = trial }
    lookAtNumber()
  }

  /// The desk of a window. In a test there may be none, or one that only listens.
  private var paper: DeskController? { desk as? DeskController }

  /// The paper goes to the number on the page in view when the panel opens and when the number goes somewhere else, but
  /// only if it is out of view. Whoever leaves the pages as they were is back where they were.
  private func lookAtNumber() {
    guard let labels else {
      if let began = labelsBegan, began.isAway { paper?.goBack(to: began.top, on: began.page) }
      return labelsBegan = nil
    }
    let place = [labels.edge.rawValue, labels.side.rawValue]
    guard labels.kind == .numbers, labelsBegan != nil, labelsBegan?.seen != place else { return }
    labelsBegan?.seen = place
    // Once the margin is open and the paper has its place beside it.
    DispatchQueue.main.async { [weak self] in
      if self?.labels?.kind == .numbers, self?.showNumber() == true { self?.labelsBegan?.isAway = true }
    }
  }

  /// The paper goes to the number on the page in view, or on the next one. Returns false if it can be seen already.
  private func showNumber() -> Bool {
    guard let index = currentPage.flatMap({ packet.index(of: $0) }),
      let page = packet.pages[index...].prefix(2).first(where: { $0.number != nil }), let number = page.number
    else { return false }
    return paper?.goJustTo(number.frame, on: page.id) == true
  }

  // MARK: What is printed there

  /// Enough to know how a document is made, and no more than is read in a moment.
  private static let pagesToRead = 12

  private var pagesToAsk: [(position: Int, page: Page)] {
    var places = Array(packet.pages.indices.prefix(Self.pagesToRead))
    if let current = currentPage.flatMap({ packet.index(of: $0) }), !places.contains(current) { places.append(current) }
    return places.map { ($0 + 1, packet.pages[$0]) }
  }

  private func learnAboutLabels() {
    for (_, page) in pagesToAsk { texts.read(page) }
    labelFacts = LabelFacts(hasNumbers: Self.areNumbered(printedWords))
    let (pages, reader) = (Array(packet.pages.prefix(60)), engines.pages)
    Task { [weak self] in
      let hasScan = await Self.hasScan(pages, reader)
      if hasScan { self?.labelFacts.hasScan = true }
    }
  }

  private nonisolated static func hasScan(_ pages: [Page], _ reader: any PageReading) async -> Bool {
    pages.contains { reader.isScan($0) }
  }

  /// More of the pages were read while the panel is open.
  func labelsWereRead() {
    guard let labels else { return }
    let hasNumbers = Self.areNumbered(printedWords)
    if labelFacts.hasNumbers != hasNumbers { labelFacts.hasNumbers = hasNumbers }
    if matched(labels) != labels { showLabels() }
  }

  private var printedWords: [(position: Int, size: CGSize, words: [PageWord])] {
    pagesToAsk.filter { texts.isRead($0.page) }.map { ($0.position, $0.page.size, texts.words(on: $0.page)) }
  }

  /// Whether a number stands near the edge of a page, and the next one in the same place of the next page, or in the one
  /// across from it as in a book.
  static func areNumbered(_ pages: [(position: Int, size: CGSize, words: [PageWord])]) -> Bool {
    func numbers(_ page: (position: Int, size: CGSize, words: [PageWord])) -> [(value: Int, at: CGPoint)] {
      page.words.compactMap { word in
        let at = CGPoint(x: word.area.midX, y: word.area.midY)
        guard at.y < page.size.height * 0.12 || at.y > page.size.height * 0.88,
          let value = Int(word.text.trimmingCharacters(in: .punctuationCharacters)), (1...9_999).contains(value)
        else { return nil }
        return (value, at)
      }
    }
    return zip(pages, pages.dropFirst()).contains { page, next in
      guard next.position == page.position + 1 else { return false }
      let after = numbers(next)
      return numbers(page).contains { value, at in
        after.contains {
          $0.value == value + 1 && abs($0.at.y - at.y) < 8
            && (abs($0.at.x - at.x) < 24 || abs($0.at.x - (page.size.width - at.x)) < 24)
        }
      }
    }
  }

  /// With the numbers beside what is printed near the edge and not on it. They stay at the distance that was asked for if
  /// there is room, or go to the nearest one that is free on the pages that were read. One that is full to its edge has no
  /// room anywhere, and must not put the numbers of all others on their print.
  private func offPrint(_ choices: LabelChoices) -> LabelChoices {
    guard choices.kind == .numbers, let asked = choices.askedDistance, choices.saysSomething else { return choices }
    let (which, count) = (LabelPages(choices), packet.pages.count)
    let pages = pagesToAsk.filter { which.includes($0.position, of: count) && texts.isRead($0.page) }
    func freePages(_ distance: CGFloat) -> Int {
      var tried = choices
      tried.distance = distance
      let numbers = PageNumbers(tried)
      return pages.count { position, page in
        guard let frame = numbers.frame(on: page.size, at: position, of: count)?.insetBy(dx: -4, dy: -2) else {
          return true
        }
        return !texts.words(on: page).contains { $0.area.intersects(frame) }
      }
    }
    var choices = choices
    var most = freePages(asked)
    choices.distance = asked
    for distance in [36, 28, 22, 18, 48, 60, 72] as [CGFloat] where most < pages.count {
      let free = freePages(distance)
      if free > most { (most, choices.distance) = (free, distance) }
    }
    return choices
  }

  /// The number of the first page that has one, if nobody chooses another. Nil if that isn't known here.
  var firstNumber: Int? {
    guard let labels, !labels.countsLeftOut else { return nil }
    let (which, count) = (LabelPages(labels), packet.pages.count)
    return (1...max(count, 1)).first { which.includes($0, of: count) }
  }

  /// They are on the pages already, and are being changed.
  var labelsAreThere: Bool {
    switch labels?.kind {
    case .numbers: packet.labels.numbers != nil
    case .watermark: packet.labels.watermark != nil
    case nil: false
    }
  }

  /// How many pages have what is chosen.
  var labelledPages: Int {
    packet.pages.count { page in labels?.kind == .numbers ? page.number != nil : page.watermark != nil }
  }

  /// Puts them on the pages as they are chosen, in one step of undo.
  func putLabels() {
    guard let labels, labels.saysSomething else { return }
    takeLabels(asSeen: true)
    desk?.takeKeyboard()
    guard labels.kind == .numbers else { return }
    // The paper has other room without the margin beside it, and what was just added could be out of view.
    DispatchQueue.main.async { [weak self] in
      if self?.paper?.seesNumber == false { _ = self?.showNumber() }
    }
  }

  /// For whoever goes on without pressing *Add*. What was chosen or typed is kept, as a text is that is being typed. What
  /// was only looked at goes, and the pages stop showing it. *Cancel* and Escape throw away both.
  ///
  /// - Parameter asSeen: Pages are about to leave. They go as they are seen, whatever was done in the panel.
  func takeLabels(asSeen: Bool = false) {
    guard let labels else { return }
    // Whoever goes on stays here.
    labelsBegan = nil
    guard asSeen || labelsAreChosen else { return self.labels = nil }
    let new = tried(matched(labels))
    let isThere = labelsAreThere
    if labels.saysSomething { Settled.setLabels(labels) }
    self.labels = nil
    guard new != packet.labels else { return }
    // Without words there is nothing on the pages any more, and that is what they show.
    let name =
      switch (labels.kind, labels.saysSomething) {
      case (.numbers, false): "Remove Page Numbers"
      case (.numbers, true): isThere ? "Change Page Numbers" : "Add Page Numbers"
      case (.watermark, false): "Remove Watermark"
      case (.watermark, true): isThere ? "Change Watermark" : "Add Watermark"
      }
    change { $0.setLabels(new, named: name) }
  }

  /// Leaves the pages as they were. The button that was pressed goes with the panel, and the keyboard goes back to them.
  func cancelLabels() {
    labels = nil
    desk?.takeKeyboard()
  }

  /// Takes the numbers or the watermark off all pages.
  func removeLabels() {
    guard let kind = labels?.kind else { return }
    var new = packet.labels
    switch kind {
    case .numbers: new.numbers = nil
    case .watermark: new.watermark = nil
    }
    (labelsBegan, labels) = (nil, nil)
    change { $0.setLabels(new, named: kind == .numbers ? "Remove Page Numbers" : "Remove Watermark") }
    desk?.takeKeyboard()
  }

  /// The document with the numbers and the watermark that were added, and never with those that are only tried: for what
  /// was asked for before the panel was opened, and is still being made.
  var packetAsAdded: Packet {
    var added = packet
    added.trial = nil
    return added
  }

  /// Pages that are carried out of the window, as they are seen.
  func pagesAsSeen(_ ids: [Page.ID]) -> [Page] {
    finishLargeStep()
    takeLabels(asSeen: true)
    endUnchangedRewriting()
    return ids.compactMap { packet.page($0) }
  }

  /// The labels of the pages with what is chosen in the place of the one kind.
  private func tried(_ choices: LabelChoices) -> PageLabels {
    var labels = packet.labels
    switch choices.kind {
    case .numbers: labels.numbers = choices.saysSomething ? PageNumbers(choices) : nil
    case .watermark: labels.watermark = choices.saysSomething ? Watermark(choices) : nil
    }
    return labels
  }

  /// With the font and size of the small print of the document, if that is chosen. A scan has none, and gets the Mac's.
  private func matched(_ choices: LabelChoices) -> LabelChoices {
    guard choices.matchesPage else { return offPrint(choices) }
    var matched = choices
    let style = packet.pages.prefix(8).lazy.compactMap { self.texts.words(on: $0).usualStyle }.first
    matched.font = style?.regular
    matched.size = style.map { (min(max($0.size, 8), 11) * 2).rounded() / 2 } ?? 10
    return offPrint(matched)
  }
}

extension DeskController {
  /// What is seen at the top of the window, on its page.
  var whereItIs: (page: Page.ID, point: CGPoint)? {
    layout.nearestPage(to: origin).map { (layout.sheets[$0].id, layout.sheets[$0].onPage(origin)) }
  }

  /// Goes back to where `whereItIs` was, also if the pages have another size now.
  func goBack(to point: CGPoint, on page: Page.ID) {
    guard let sheet = sheet(of: page) else { return }
    go(to: sheet.onDesk(point), isGentle: true)
  }

  /// Whether any page number can be seen.
  var seesNumber: Bool {
    layout.pages(from: free.minY, to: free.maxY).contains { index in
      let sheet = layout.sheets[index]
      return model.page(sheet.id)?.number.map { free.contains(sheet.onDesk($0.frame)) } == true
    }
  }

  /// Goes just as far as it has to for something small to be seen, 24 from the edge. Returns false if it can be seen.
  func goJustTo(_ area: CGRect, on page: Page.ID) -> Bool {
    guard let sheet = sheet(of: page), let index = layout.index(of: page) else { return false }
    let (target, free) = (sheet.onDesk(area), free)
    guard !free.contains(target) else { return false }
    var point = resting
    if target.minY < free.minY {
      point.y += target.minY - free.minY - 24
    } else if target.maxY > free.maxY {
      point.y += target.maxY - free.maxY + 24
    }
    if target.minX < free.minX {
      point.x += target.minX - free.minX - 24
    } else if target.maxX > free.maxX {
      point.x += target.maxX - free.maxX + 24
    }
    point.y = layout.held(point.y, on: index)
    guard point != resting else { return false }
    go(to: point, isGentle: true)
    return true
  }
}

extension LabelPlace {
  init(_ choices: LabelChoices) {
    self.init(
      edge: Edge(rawValue: choices.edge.rawValue) ?? .bottom, side: Side(rawValue: choices.side.rawValue) ?? .centre,
      distance: choices.distance)
  }
}

extension LabelPages {
  init(_ choices: LabelChoices) {
    self.init(
      Kind(rawValue: choices.pages.rawValue) ?? .all, from: choices.from, to: choices.to,
      countsLeftOut: choices.countsLeftOut)
  }
}

extension LabelLook {
  init(_ choices: LabelChoices) {
    let ink: Mark.Ink =
      switch choices.colour {
      case .black: .black
      case .blue: .blue
      case .rust: .pencil
      }
    self.init(
      font: choices.font, size: choices.size, ink: ink, isBold: choices.isBold,
      hasGround: choices.kind == .numbers && choices.hasGround, matchesPage: choices.matchesPage)
  }
}

extension PageNumbers {
  init(_ choices: LabelChoices) {
    self.init(
      words: choices.words, numerals: Numerals(rawValue: choices.numerals.rawValue) ?? .arabic, start: choices.start,
      place: LabelPlace(choices), pages: LabelPages(choices), look: LabelLook(choices))
  }
}

extension Watermark {
  init(_ choices: LabelChoices) {
    self.init(
      words: choices.words, isAcross: choices.isAcross, strength: choices.strength.share,
      place: LabelPlace(choices), pages: LabelPages(choices), look: LabelLook(choices))
  }
}

extension LabelChoices {
  init(_ numbers: PageNumbers) {
    self.init(.numbers)
    words = numbers.words
    numerals = Numerals(rawValue: numbers.numerals.rawValue) ?? .arabic
    start = numbers.start
    take(numbers.place, numbers.pages, numbers.look)
  }

  init(_ watermark: Watermark) {
    self.init(.watermark)
    words = watermark.words
    isAcross = watermark.isAcross
    strength = Strength(watermark.strength)
    take(watermark.place, watermark.pages, watermark.look)
  }

  private mutating func take(_ place: LabelPlace, _ pages: LabelPages, _ look: LabelLook) {
    edge = Edge(rawValue: place.edge.rawValue) ?? edge
    side = Side(rawValue: place.side.rawValue) ?? side
    distance = place.distance
    self.pages = Pages(rawValue: pages.kind.rawValue) ?? .all
    (from, to, countsLeftOut) = (pages.from, pages.to, pages.countsLeftOut)
    (font, size, isBold, hasGround, matchesPage) = (look.font, look.size, look.isBold, look.hasGround, look.matchesPage)
    colour =
      switch look.ink {
      case .blue: .blue
      case .pencil: .rust
      default: .black
      }
  }
}

extension Settled {
  /// How the numbers or the watermark looked last time and where they stood, for the next document. What they said isn't
  /// among it: the settings aren't encrypted, and the next document may be somebody else's.
  static func labels(_ kind: LabelChoices.Kind) -> LabelChoices? {
    store.data(forKey: key(kind)).flatMap { try? JSONDecoder().decode(LookOfLabels.self, from: $0) }.map { look in
      var choices = LabelChoices(kind)
      look.dress(&choices)
      return choices
    }
  }

  static func setLabels(_ choices: LabelChoices) {
    store.set(try? JSONEncoder().encode(LookOfLabels(choices)), forKey: key(choices.kind))
  }

  /// Version 0.9.1 kept the words too, in the open. They go the first time that a newer one starts, and the look stays.
  static func forgetWordsOfLabels() {
    for kind in [LabelChoices.Kind.numbers, .watermark] where store.object(forKey: key(kind)) != nil {
      if let look = labels(kind) { setLabels(look) } else { store.removeObject(forKey: key(kind)) }
    }
  }

  /// Whether the panel shows all there is to choose.
  static var showsMoreLabels: Bool {
    get { store.bool(forKey: "ShowsMoreLabels") }
    set { store.set(newValue, forKey: "ShowsMoreLabels") }
  }

  private static func key(_ kind: LabelChoices.Kind) -> String {
    kind == .numbers ? "LastPageNumbers" : "LastWatermark"
  }
}

/// All of a choice of page numbers or a watermark that may stand in the settings. It has no place for words, so nobody
/// can keep them by mistake. The names are those of `LabelChoices`, which 0.9.1 kept as a whole.
private struct LookOfLabels: Codable {
  private var edge: LabelChoices.Edge
  private var side: LabelChoices.Side
  private var distance: CGFloat
  private var numerals: LabelChoices.Numerals
  private var font: String?
  private var matchesPage: Bool
  private var size: CGFloat?
  private var colour: LabelChoices.Colour
  private var isBold: Bool
  private var hasGround: Bool
  private var isAcross: Bool
  private var strength: LabelChoices.Strength

  init(_ choices: LabelChoices) {
    (edge, side, numerals) = (choices.edge, choices.side, choices.numerals)
    // Where it went to in this document says nothing about the next one.
    distance = choices.askedDistance ?? choices.distance
    (font, matchesPage, size, colour) = (choices.font, choices.matchesPage, choices.size, choices.colour)
    (isBold, hasGround, isAcross, strength) = (choices.isBold, choices.hasGround, choices.isAcross, choices.strength)
  }

  func dress(_ choices: inout LabelChoices) {
    (choices.edge, choices.side, choices.distance, choices.numerals) = (edge, side, distance, numerals)
    (choices.font, choices.matchesPage, choices.size, choices.colour) = (font, matchesPage, size, colour)
    (choices.isBold, choices.hasGround) = (isBold, hasGround)
    (choices.isAcross, choices.strength) = (isAcross, strength)
  }
}
