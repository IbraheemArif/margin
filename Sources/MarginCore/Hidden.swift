import CoreGraphics
import Foundation

/// What is hidden in a document: everything that a way out of it has to know, whether pages are sent, saved, printed,
/// split or dragged out, and what the file is called.
///
/// It is made from a whole `Packet` and in no other way. So nobody can ask about the pages that leave and forget the
/// others, those that were left out, or what was cut off. Only a page that was deleted has no say any more. It is about
/// one moment, and is made anew each time
/// something is about to leave: `isStill(in:)` says whether one from before is still right.
///
/// It begins by trusting nothing. Whatever is under black tells something until somebody has said that everybody uses the
/// word, and a page counts as not looked through until its words were handed over. So whoever forgets a step gets a
/// question too many, and never a copy that says nothing.
public struct Hidden: Sendable {
  /// What lies under one black area, as it is printed or as it was typed.
  public struct Text: Hashable, Sendable {
    public let text: String
    public let isTyped: Bool

    public init(_ text: String, isTyped: Bool) {
      self.text = text
      self.isTyped = isTyped
    }
  }

  /// Some words to look for.
  public struct Word: Hashable, Sendable {
    public enum Kind: Int, Sendable {
      /// Everybody uses them, such as *Address*. That they stand elsewhere is no reason to stop anybody.
      case ordinary
      case telling
      /// Nothing but somebody's name, so that a part of it says who it is.
      case name
    }

    public let text: String
    public let kind: Kind

    public init(_ text: String, _ kind: Kind) {
      self.text = text
      self.kind = kind
    }
  }

  private struct Black: Equatable, Sendable {
    let mark: Mark.ID
    let page: Page.ID
    let area: CGRect
    /// Whether it lies on what can be seen of its page.
    let isInSight: Bool
    /// What is under it, as far as that is known.
    var texts: [Text]
    /// Nobody has said what is printed under it. There may be nothing.
    let isBlind: Bool
  }

  private var black: [Black]
  /// The same as it was found in the packet.
  private let found: [Black]
  /// Which of them nobody has said the print of, page by page.
  private var blind: [Page.ID: [Int]] = [:]
  /// Pages with black on them that nobody has read, as they are without a crop.
  public private(set) var pagesToRead: [Page]

  private var kinds: [String: Word.Kind] = [:]
  private var order: [String] = []
  /// The pages on which each of the words is under black that can be seen.
  private var pagesWithBlack: [String: Set<Page.ID>] = [:]
  private var marks: [String: Set<Mark.ID>] = [:]
  /// The words, and the numbers among them by themselves, ready for looking for them.
  private var sought: [HeldText] = []
  private var soughtTexts: Set<String> = []
  /// The letters of what a name of a file mustn't say, and how many of them it takes at least.
  private(set) var notInNames: [String: Int] = [:]

  /// Where the words are written on the pages that leave, whether or not black lies on them.
  private var placesByPage: [Page.ID: [LastLook.Place]] = [:]
  private var lookedThrough: Set<Page.ID> = []

  public init(in packet: Packet) {
    self.init(unsortedIn: packet)
    for (index, black) in black.enumerated() where black.isBlind { blind[black.page, default: []].append(index) }
    pagesToRead =
      blind.isEmpty ? [] : packet.everyPage.filter { [blind] in blind[$0.id] != nil }.map(\.uncropped)
    sort([:])
  }

  private init(unsortedIn packet: Packet) {
    found = Self.black(in: packet)
    (black, pagesToRead) = (found, [])
  }

  /// A name for whoever can't wait until pages were read, such as while a page is being dragged. It is asked on the main
  /// thread, so of thousands of words only those are looked at that may be in it.
  ///
  /// - Parameter sorted: What `sort(_:)` takes, for these texts.
  public static func cleaned(
    _ name: String, in packet: Packet, orElse other: String, sorted: ([Text]) -> [Text: [Word]]
  ) -> CopyName {
    var hidden = Hidden(unsortedIn: packet)
    let letters = HeldText.words(of: name).joined()
    for index in hidden.black.indices {
      hidden.black[index].texts.removeAll { !HeldText.words(of: $0.text).contains(where: letters.contains) }
    }
    hidden.sort(sorted(hidden.texts))
    return hidden.cleaned(name, orElse: other)
  }

  /// Whether anything is black in a document. Otherwise nothing has to be looked for.
  public static func isAnything(in packet: Packet) -> Bool {
    packet.everyPage.contains { !$0.isGone && $0.everyMark.contains(where: \.isBlackout) }
  }

  /// What lies under the black of a document as far as it is known without reading anything, each once.
  public static func texts(in packet: Packet) -> [Text] { Hidden(unsortedIn: packet).texts }

  private static func black(in packet: Packet) -> [Black] {
    packet.everyPage.filter { !$0.isGone }.flatMap { page -> [Black] in
      let areas = page.everyMark.filter(\.isBlackout)
      guard !areas.isEmpty else { return [] }
      let shift = page.shiftWithoutCrop
      let typed = page.everyMark.filter(\.isTyped)
      let above = linesAbove(areas)
      return areas.compactMap { mark in
        guard let blackout = mark.blackout else { return nil }
        var texts = Page.texts(under: blackout, among: typed)
        // A name can end on the next line, and each line has an area of its own.
        if let first = above[mark.id], let next = blackout.text {
          texts.append(Text(first + " " + next, isTyped: false))
        }
        return Black(
          mark: mark.id, page: page.id, area: blackout.area.offsetBy(dx: shift.x, dy: shift.y),
          isInSight: mark.touches(page.size), texts: texts, isBlind: blackout.text == nil)
      }
    }
  }

  /// What is printed under the black over the line above each area, in whatever order somebody has drawn them.
  private static func linesAbove(_ areas: [Mark]) -> [Mark.ID: String] {
    let lines = areas.compactMap { mark in
      mark.blackout.flatMap { black in black.text.map { (mark.id, black.area, $0) } }
    }
    .sorted { $0.1.maxY > $1.1.maxY }
    var above: [Mark.ID: String] = [:]
    for (index, line) in lines.enumerated() {
      // Those before it lie higher. There can be a few beside each other, in columns.
      above[line.0] = lines[max(index - 12, 0)..<index].last { line.1.follows($0.1) }?.2
    }
    return above
  }

  /// Whether the same is hidden in the document as when this was made.
  public func isStill(in packet: Packet) -> Bool { found == Self.black(in: packet) }

  // MARK: What is under the black

  /// Everything that lies under black, each once.
  public var texts: [Text] {
    var seen: Set<Text> = []
    return black.flatMap(\.texts).filter { seen.insert($0).inserted }
  }

  /// Takes the words that are printed on one of the `pagesToRead`. Nil says that they couldn't be read, and then the page
  /// is named with those that nobody has looked through.
  public mutating func learn(_ printed: [FoundWord]?, on page: Page.ID) {
    guard let printed, let blind = blind.removeValue(forKey: page) else { return }
    pagesToRead.removeAll { $0.id == page }
    for index in blind {
      let covered = printed.filter { black[index].area.hidesPart(of: $0.area) }.map(\.text)
      guard !covered.isEmpty else { continue }
      let text = Text(covered.joined(separator: " "), isTyped: false)
      black[index].texts.append(text)
      take([Word(text.text, .name)], of: black[index])
    }
  }

  /// Takes what has to be looked for because of each of the `texts`: itself, and the names in the middle of it. One that
  /// isn't among them is looked for as it is, and tells something.
  public mutating func sort(_ sorted: [Text: [Word]]) {
    (kinds, order, sought, soughtTexts) = ([:], [], [], [])
    (pagesWithBlack, marks, notInNames) = ([:], [:], [:])
    for black in black {
      for text in black.texts { take(sorted[text] ?? [Word(text.text, .name)], of: black) }
    }
  }

  private mutating func take(_ words: [Word], of black: Black) {
    for word in words {
      marks[word.text, default: []].insert(black.mark)
      if black.isInSight { pagesWithBlack[word.text, default: []].insert(black.page) }
      guard let known = kinds[word.text] else {
        kinds[word.text] = word.kind
        order.append(word.text)
        keepOutOfNames(word)
        for text in LastLook.heldWords(in: [word.text]) where soughtTexts.insert(text).inserted {
          sought.append(HeldText(text))
        }
        continue
      }
      if known.rawValue < word.kind.rawValue {
        kinds[word.text] = word.kind
        keepOutOfNames(word)
      }
    }
  }

  private mutating func keepOutOfNames(_ word: Word) {
    guard word.kind != .ordinary else { return }
    let held = HeldText(word.text)
    func keepOut(_ text: String, least: Int) {
      let letters = HeldText.words(of: text).joined()
      notInNames[letters] = min(least, notInNames[letters] ?? least)
    }
    // Of *Passport 5550104728* only the number has to go.
    let parts = held.tellingParts
    for text in parts.isEmpty ? [held.original] : parts { keepOut(text, least: 4) }
    guard word.kind == .name else { return }
    // *de* and *van* are nobody's name, and *Li* is.
    for part in word.text.split(whereSeparator: { !$0.isLetter && $0 != "'" && $0 != "’" }) {
      if part.first?.isLowercase != true { keepOut(String(part), least: 2) }
    }
  }

  /// Everything that is to be looked for, in the order of the pages.
  public var words: [Word] { order.map { Word($0, kinds[$0] ?? .name) } }

  /// Whether some words give something away. Those that nobody has said anything about do.
  public func tells(_ text: String) -> Bool { kinds[text] != .ordinary }

  /// The black areas because of which some words are looked for.
  public func black(over text: String) -> Set<Mark.ID> { marks[text] ?? [] }

  /// Whether it is under black on one of these pages, where it can be seen. Otherwise nobody can look there whether the
  /// black lies on the words.
  func isBlack(_ text: String, on pages: Set<Page.ID>) -> Bool {
    pagesWithBlack[text].map { !$0.isDisjoint(with: pages) } ?? false
  }

  // MARK: Where else it is written

  /// Whether there is anything to look for on the pages that leave.
  public var isLookedFor: Bool { !sought.isEmpty }

  /// What somebody found who looked through one page that is about to leave.
  public struct Look: Sendable {
    fileprivate let page: Page.ID
    fileprivate let places: [LastLook.Place]
    fileprivate let isRead: Bool
  }

  /// Looks through a page that is about to leave, for what is printed on it and what was typed. Several can be looked
  /// through at once. A page counts as looked through once somebody hands over what came of it.
  ///
  /// - Parameter printed: Nil if it couldn't be read.
  public func look(at page: Page, printed: [FoundWord]?) -> Look {
    let places = (page.typed.map(\.words) + [printed ?? []]).flatMap {
      LastLook.places(of: sought, on: page.id, among: $0)
    }
    return Look(page: page.id, places: places, isRead: printed != nil)
  }

  public mutating func take(_ look: Look) {
    guard isLookedFor else { return }
    add(look.places)
    if look.isRead { lookedThrough.insert(look.page) }
  }

  /// Takes places that somebody found in another way.
  public mutating func add(_ places: [LastLook.Place]) {
    for place in places { placesByPage[place.page, default: []].append(place) }
  }

  public func places(on pages: [Page]) -> [LastLook.Place] { pages.flatMap { placesByPage[$0.id] ?? [] } }

  /// The pages where nobody looked, because they couldn't be read: those of a copy, and any with black on it whose words
  /// nobody knows.
  public func unread(in pages: [Page]) -> [Page.ID] {
    let going = isLookedFor ? pages.map(\.id).filter { !lookedThrough.contains($0) } : []
    return going + pagesToRead.map(\.id).filter { !going.contains($0) }
  }
}

extension Page {
  /// What lies under a black area: the print, as somebody read it, and what was typed here, as it is now. Each by itself,
  /// because a label and the answer beside it are two things to look for.
  fileprivate static func texts(under blackout: Blackout, among typed: [Mark]) -> [Hidden.Text] {
    let printed = blackout.text.map { [Hidden.Text($0, isTyped: false)] } ?? []
    return printed
      + typed.compactMap { mark in mark.typed(under: blackout.area).map { Hidden.Text($0, isTyped: true) } }
      .filter { typed in blackout.text.map { !HeldText(typed.text).isFound(in: $0) } ?? true }
  }

  private func texts(under blackout: Blackout) -> [Hidden.Text] {
    Self.texts(under: blackout, among: everyMark.filter(\.isTyped))
  }

  public func words(under blackout: Blackout) -> [String] { texts(under: blackout).map(\.text) }

  /// Whether black lies on something that was typed, also if only on a part of it.
  public func isCovered(_ typed: Mark) -> Bool {
    marks.contains { mark in mark.blackout.map { typed.typed(under: $0.area) != nil } ?? false }
  }

  /// Only what was typed there.
  public func typed(under blackout: Blackout) -> [String] { texts(under: blackout).filter(\.isTyped).map(\.text) }

  /// What is under all of its black areas, also under those that are cut off. Somebody meant to hide it, wherever else it
  /// is written.
  public var coveredWords: [String] { everyMark.compactMap(\.blackout).flatMap(words(under:)) }

  /// From where something lies on what is left of the page to where it lies on all of it.
  fileprivate var shiftWithoutCrop: CGPoint {
    guard isTrimmed else { return .zero }
    return CGPoint.zero.applying(sheet.fromFile.inverted()).applying(uncropped.sheet.fromFile)
  }

  fileprivate var uncropped: Page {
    guard isTrimmed else { return self }
    var page = self
    page.sheet.trim = nil
    return page
  }
}

extension CGRect {
  /// Whether it covers the line right under another one.
  fileprivate func follows(_ line: CGRect) -> Bool {
    midY < line.minY && line.minY - maxY < line.height && minX < line.maxX && maxX > line.minX
  }

  /// Whether nobody can read all of a word that lies under this, because the whole of it or at least a letter is gone. A
  /// line above or below that it only grazes isn't meant.
  public func hidesPart(of word: CGRect) -> Bool {
    let part = intersection(word)
    guard !part.isNull, word.width > 0, word.height > 0 else { return false }
    let isLevel = word.width >= word.height
    let (along, across) = isLevel ? (part.width, part.height) : (part.height, part.width)
    let (length, height) = isLevel ? (word.width, word.height) : (word.height, word.width)
    return across > height * 0.4 && along > min(length * 0.4, height * 0.5)
  }
}
