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

  /// One thing to look for because of what was covered: a name, a number, an address.
  public struct Word: Hashable, Sendable {
    /// A part of a name.
    public struct Part: Hashable, Sendable {
      public enum Kind: Sendable {
        /// It says who it is by itself, because no dictionary has it or nothing else was covered. With a capital, because it
        /// was covered with one.
        case alone
        /// It says it by itself, also written small: *whitlock*.
        case anywhere
        /// A word of the language as well, which says it together with another part, *Grace Young* and *Young, Grace*, or
        /// after a title: *Ms Young*.
        case paired
        /// *de la*, which stands between the others.
        case between
      }

      public let text: String
      public let kind: Kind

      public init(_ text: String, _ kind: Kind) {
        self.text = text
        self.kind = kind
      }
    }

    /// What it is called: as it was covered.
    public let text: String
    /// Only of a name.
    public let parts: [Part]
    /// What to look for because of anything else, as a whole and however it is spaced.
    public let ways: [String]
    /// Other ways to write the same, which only count where they stand by themselves: *2026-04-02* isn't said by the end of
    /// one day and the beginning of the next.
    public let others: [String]

    public init(_ text: String, ways: [String]? = nil, others: [String] = []) {
      (self.text, self.ways, self.others, parts) = (text, ways ?? [text], others, [])
    }

    /// What is only looked for in these very words, one after the other: *12 High Street*.
    public init(asItStands text: String) { self.init(text, ways: [], others: [text]) }
    var isAsItStands: Bool { parts.isEmpty && ways.isEmpty }

    public init(name text: String, _ parts: [Part]) {
      (self.text, self.parts, ways, others) = (text, parts, [], [])
    }

    /// The same words, covered twice: in one place perhaps by themselves, and in another beside something else.
    fileprivate func merged(with other: Word) -> Word {
      guard !parts.isEmpty, !other.parts.isEmpty else { return self }
      let alone = Set(other.parts.filter { $0.kind == .alone }.map(\.text))
      return Word(name: text, parts.map { $0.kind == .paired && alone.contains($0.text) ? Part($0.text, .alone) : $0 })
    }
  }

  /// They stand before a name and say that it is one, in small letters and without points.
  public static let titles: Set = [
    "dame", "dhr", "dna", "don", "dona", "dr", "dª", "frau", "herr", "kum", "madame", "mevr", "miss", "mlle", "mme",
    "monsieur", "mr", "mrs", "ms", "mx", "prof", "professor", "senor", "senora", "shri", "sig", "signor", "signora",
    "sigra",
    "sir", "smt", "sr", "sra", "srta",
  ]

  private struct Black: Equatable, Sendable {
    let mark: Mark.ID
    let page: Page.ID
    let area: CGRect
    /// Whether it lies on what can be seen of its page.
    let isInSight: Bool
    /// What is under it, as far as that is known.
    var texts: [Text]
    /// With the end of the line above it, which has an area of its own. Nobody finds this in one piece under black.
    var across: Text?
    /// Nobody has said what is printed under it. There may be nothing.
    let isBlind: Bool

    var printed: String? { texts.first { !$0.isTyped }?.text }
  }

  private var black: [Black]
  /// The other black, if only some of it is of interest. What lies under it says whether a word is a part of something.
  private var besides: [Black] = []
  /// The same as it was found in the packet.
  private let found: [Black]
  /// Which of them nobody has said the print of, page by page.
  private var blind: [Page.ID: [Int]] = [:]
  /// Pages with black on them that nobody has read, as they are without a crop.
  public private(set) var pagesToRead: [Page]
  /// What was printed under those, once they were read. Empty where there was nothing.
  private var read: [Mark.ID: String] = [:]

  private var known: [String: Word] = [:]
  private var order: [String] = []
  /// The pages on which each of the words is under black that can be seen.
  private var pagesWithBlack: [String: Set<Page.ID>] = [:]
  private var marks: [String: Set<Mark.ID>] = [:]
  private var sought: [HeldText] = []
  /// The letters of what a name of a file mustn't say, and how many of them it takes at least.
  private(set) var notInNames: [String: Int] = [:]

  /// Where the words are written on the pages that leave, whether or not black lies on them.
  private var placesByPage: [Page.ID: [LastLook.Place]] = [:]
  private var lookedThrough: Set<Page.ID> = []

  /// - Parameter marks: Only what lies under these black areas is of interest, such as those that were just drawn. Nil for
  ///   every one, as a copy needs it.
  public init(in packet: Packet, under marks: Set<Mark.ID>? = nil) {
    self.init(unsortedIn: packet)
    if let marks { only(under: marks) }
    for (index, black) in black.enumerated() where black.isBlind { blind[black.page, default: []].append(index) }
    pagesToRead =
      blind.isEmpty ? [] : packet.everyPage.filter { [blind] in blind[$0.id] != nil }.map(\.uncropped)
    sort([:])
  }

  private init(unsortedIn packet: Packet) {
    found = Self.black(in: packet)
    (black, pagesToRead) = (found, [])
  }

  private mutating func only(under marks: Set<Mark.ID>) {
    besides = black.filter { !marks.contains($0.mark) }
    black.removeAll { !marks.contains($0.mark) }
  }

  /// A name for whoever can't wait until pages were read, such as while a page is being dragged. It is asked on the main
  /// thread, so of thousands of words only those are looked at that may be in it.
  ///
  /// While some black says nothing, nobody can tell whether the name says what is under it, and it is called `other`.
  ///
  /// - Parameter sorted: What `sort(_:)` takes, for these texts.
  public static func cleaned(
    _ name: String, in packet: Packet, orElse other: String, sorted: ([Text]) -> [Text: [Word]]
  ) -> CopyName {
    var hidden = Hidden(unsortedIn: packet)
    guard !hidden.black.contains(where: \.isBlind) else { return .neutral(other) }
    let letters = HeldText.words(of: name).joined()
    for index in hidden.black.indices {
      hidden.black[index].texts.removeAll { !HeldText.words(of: $0.text).contains(where: letters.contains) }
      if hidden.black[index].texts.isEmpty { hidden.black[index].across = nil }
    }
    hidden.sort(sorted(hidden.texts))
    return hidden.cleaned(name, orElse: other)
  }

  /// Whether anything is black in a document. Otherwise nothing has to be looked for.
  public static func isAnything(in packet: Packet) -> Bool {
    packet.everyPage.contains { !$0.isGone && $0.everyMark.contains(where: \.isBlackout) }
  }

  /// What lies under the black of a document as far as it is known without reading anything, each once.
  public static func texts(in packet: Packet, under marks: Set<Mark.ID>? = nil) -> [Text] {
    var hidden = Hidden(unsortedIn: packet)
    if let marks { hidden.only(under: marks) }
    return hidden.texts
  }

  private static func black(in packet: Packet, asIfUnread read: [Mark.ID: String] = [:]) -> [Black] {
    packet.everyPage.filter { !$0.isGone }.flatMap { page -> [Black] in
      let areas = page.everyMark.filter(\.isBlackout).map { read[$0.id] == nil ? $0 : $0.elsewhere }
      guard !areas.isEmpty else { return [] }
      let shift = page.shiftWithoutCrop
      let typed = page.everyMark.filter(\.isTyped)
      var black = areas.compactMap { mark -> Black? in
        guard let blackout = mark.blackout else { return nil }
        return Black(
          mark: mark.id, page: page.id, area: blackout.area.offsetBy(dx: shift.x, dy: shift.y),
          isInSight: mark.touches(page.size), texts: Page.texts(under: blackout, among: typed),
          isBlind: blackout.text == nil)
      }
      let across = across(black)
      for index in black.indices { black[index].across = across[black[index].mark] }
      return black
    }
  }

  /// What each area of a page says with the one over the line above it, in whatever order somebody has drawn them. A name
  /// can end on the next line, and each line has an area of its own.
  private static func across(_ black: [Black]) -> [Mark.ID: Text] {
    let lines = black.compactMap { black in black.printed.map { (black.mark, black.area, $0) } }
      .sorted { $0.1.maxY > $1.1.maxY }
    var across: [Mark.ID: Text] = [:]
    for (index, line) in lines.enumerated() {
      // Those before it lie higher. There can be a few beside each other, in columns.
      let above = lines[max(index - 12, 0)..<index].last { line.1.follows($0.1) }
      across[line.0] = above.map { Text($0.2 + " " + line.2, isTyped: false) }
    }
    return across
  }

  /// The words without what stands around them and has no letter and no digit, such as the dashes between the boxes for a
  /// number. Nil if nothing is left: nobody has to look for that.
  fileprivate static func saying(_ text: String) -> String? {
    let words = text.split(whereSeparator: \.isWhitespace)
    func says(_ word: Substring) -> Bool { word.contains { $0.isLetter || $0.isNumber } }
    guard let first = words.first(where: says), let last = words.last(where: says) else { return nil }
    return String(text[first.startIndex..<last.endIndex])
  }

  /// What was read under black that said nothing, as far as it still lies where it did.
  func read(in packet: Packet) -> [Mark.ID: String] {
    guard !read.isEmpty else { return [:] }
    let areas = Dictionary(black.map { ($0.mark, $0.area) }, uniquingKeysWith: { first, _ in first })
    let still = Set(Self.black(in: packet).filter { $0.isBlind && areas[$0.mark] == $0.area }.map(\.mark))
    return read.filter { still.contains($0.key) }
  }

  /// Whether the same is hidden in the document as when this was made. Words that this one has read itself make no
  /// difference, if somebody else has read them by now.
  public func isStill(in packet: Packet) -> Bool { found == Self.black(in: packet, asIfUnread: read) }

  // MARK: What is under the black

  /// Everything that lies under black, each once, and what may have it as a part.
  public var texts: [Text] {
    var seen: Set<Text> = []
    let own = black.flatMap { $0.texts + [$0.across].compactMap(\.self) }.filter { seen.insert($0).inserted }
    guard !besides.isEmpty else { return own }
    let words = Set(own.flatMap { HeldText.words(of: $0.text) }.filter { $0.count > 1 })
    let numbers = words.filter { $0.contains(where: \.isNumber) }
    return own
      + besides.flatMap(\.texts).filter { text in
        guard !seen.contains(text) else { return false }
        let near = HeldText.words(of: text.text)
        let isNear =
          near.contains(where: words.contains) || !numbers.isEmpty && numbers.contains(where: near.joined().contains)
        if isNear { seen.insert(text) }
        return isNear
      }
  }

  /// Takes the words that are printed on one of the `pagesToRead`. Nil says that they couldn't be read, and then the page
  /// is named with those that nobody has looked through.
  public mutating func learn(_ printed: [FoundWord]?, on page: Page.ID) {
    guard let printed, let blind = blind.removeValue(forKey: page) else { return }
    pagesToRead.removeAll { $0.id == page }
    for index in blind {
      let covered = printed.filter { black[index].area.hidesPart(of: $0.area) }.inCells
      read[black[index].mark] = covered
      guard let text = Self.saying(covered) else { continue }
      black[index].texts.append(Text(text, isTyped: false))
      let word = Word(text)
      // Only added to the others. Making all of it ready again after each page would take far longer than reading them,
      // and `sort(_:)` does it once, without what is only a part of something else.
      if known[text] == nil, case let held = HeldText(word), !held.isShort { sought.append(held) }
      take([word], of: black[index])
    }
    // What goes on in the next line is known only now, also beside black that said something before.
    let across = Self.across(black.filter { $0.page == page } + besides.filter { $0.page == page })
    for index in black.indices where black[index].page == page { black[index].across = across[black[index].mark] }
  }

  /// Takes what has to be looked for because of each of the `texts`. One that isn't among them is looked for as it is.
  public mutating func sort(_ sorted: [Text: [Word]]) {
    (known, order, sought) = ([:], [], [])
    (pagesWithBlack, marks, notInNames) = ([:], [:], [:])
    for black in black {
      for text in black.texts {
        // What was typed is under it for certain, and of several lines nobody can say in which order a page has them.
        let isCertain = text.isTyped || text.text.contains("\n")
        for word in sorted[text] ?? [Word(text.text)] {
          // *First name: Grace* beside *Last name: Hill* says *Grace Hill*, and has it nowhere in one piece.
          take([word], of: black, isCertain: isCertain || !HeldText(word).isFound(in: text.text))
        }
      }
    }
    takeAcross(sorted)
    seek(beside: besides.isEmpty ? [] : besides.flatMap(\.texts).flatMap { sorted[$0] ?? [] })
  }

  /// The names that begin on one line and end on the next. Where one is complete on its line, the lines are about two
  /// people, or about somebody and a town. So is an address of nothing but labels, *12 High Street*, and *Ellis* under it
  /// makes no *Street Ellis*.
  private mutating func takeAcross(_ sorted: [Text: [Word]]) {
    let complete = words.map(CoveredParts.parts).filter { $0.count > 1 }
    let addresses = words.filter(\.isAsItStands).map(\.text).filter { text in
      text.contains(where: \.isNumber) && !text.split(separator: " ").contains { $0.first?.isLowercase == true }
    }
    for black in black {
      guard let across = black.across else { continue }
      let above = addresses.filter { across.text.contains($0) && !across.text.hasSuffix($0) }.flatMap(HeldText.words)
      let words = (sorted[across] ?? [Word(across.text)]).filter { word in
        let parts = CoveredParts.parts(of: word)
        return !word.isAsItStands && !complete.contains { $0.isSubset(of: parts) }
          && Set(above).isDisjoint(with: HeldText.words(of: word.text))
      }
      take(words, of: black, isCertain: true)
    }
  }

  /// Makes everything ready that is to be looked for, without what is only a part of something else.
  private mutating func seek(beside others: [Word]) {
    var seen = Set(order)
    let all = words + others.filter { seen.insert($0.text).inserted }
    let parts = CoveredParts(all)
    order = order.indices.filter { !parts.isLeftOut.contains($0) }.map { order[$0] }
    sought = words.map(HeldText.init).filter { !$0.isShort }
  }

  /// - Parameter isCertain: Nobody has to look whether the black really lies on the words.
  private mutating func take(_ words: [Word], of black: Black, isCertain: Bool = false) {
    for word in words {
      marks[word.text, default: []].insert(black.mark)
      if black.isInSight, !isCertain { pagesWithBlack[word.text, default: []].insert(black.page) }
      if known[word.text] == nil { order.append(word.text) }
      known[word.text] = known[word.text]?.merged(with: word) ?? word
      keepOutOfNames(word)
    }
  }

  private mutating func keepOutOfNames(_ word: Word) {
    func keepOut(_ text: String, least: Int) {
      let letters = HeldText.words(of: text).joined()
      notInNames[letters] = min(least, notInNames[letters] ?? least)
    }
    for text in word.parts.isEmpty ? word.ways + word.others + HeldText(word).tellingParts : [word.text] {
      keepOut(text, least: 4)
    }
    // *Li* is somebody's name too.
    for part in word.parts where part.kind != .between { keepOut(part.text, least: 2) }
  }

  /// Everything that is to be looked for, in the order of the pages.
  public var words: [Word] { order.compactMap { known[$0] } }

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

  /// Where some words of a page say it. This is the one way of looking for it, before a copy is made and in it.
  public func places(on page: Page.ID, among words: [FoundWord]) -> [LastLook.Place] {
    LastLook.places(of: sought, on: page, among: words)
  }

  /// The same for whoever has to measure where a word stands, and is only asked about those that matter. Nil if one of
  /// these has no place.
  public func places(on page: Page.ID, among words: [String], area: (Int) -> CGRect?) -> [LastLook.Place]? {
    LastLook.places(of: sought, on: page, among: words) { area($0).map { [$0] } }
  }

  /// Takes what a page that is about to leave says, with what was typed on it.
  ///
  /// - Parameter printed: Where its print says it. Nil if it couldn't be read.
  public mutating func look(at page: Page, printed: [LastLook.Place]?) {
    guard isLookedFor else { return }
    for typed in page.typed { add(places(on: page.id, among: typed.words)) }
    guard let printed else { return }
    add(printed)
    lookedThrough.insert(page.id)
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
    let printed = blackout.text.flatMap(Hidden.saying).map { [Hidden.Text($0, isTyped: false)] } ?? []
    return printed
      + typed.compactMap { mark in mark.typed(under: blackout.area).map { Hidden.Text($0, isTyped: true) } }
      .filter { typed in blackout.text.map { !HeldText(typed.text).isFound(in: $0) } ?? true }
  }

  private func texts(under blackout: Blackout) -> [Hidden.Text] {
    Self.texts(under: blackout, among: everyMark.filter(\.isTyped))
  }

  public func words(under blackout: Blackout) -> [String] {
    texts(under: blackout).map(\.inOneLine)
  }

  /// The same for every black area that can be seen. There can be thousands, and what was typed is looked up once for all
  /// of a page.
  public var covered: [(mark: Mark.ID, blackout: Blackout, words: [String])] {
    let typed = everyMark.filter(\.isTyped)
    return marks.compactMap { mark in
      mark.blackout.map { (mark.id, $0, Self.texts(under: $0, among: typed).map(\.inOneLine)) }
    }
  }

  /// Whether black lies on something that was typed, also if only on a part of it.
  public func isCovered(_ typed: Mark) -> Bool {
    marks.contains { mark in mark.blackout.map { typed.typed(under: $0.area) != nil } ?? false }
  }

  /// Only what was typed there.
  public func typed(under blackout: Blackout) -> [String] { texts(under: blackout).filter(\.isTyped).map(\.text) }

  /// What is under all of its black areas, also under those that are cut off. Somebody meant to hide it, wherever else it
  /// is written.
  public var coveredWords: [String] { everyMark.compactMap(\.blackout).flatMap(words(under:)) }

  /// Whether there is black that says nothing yet, over words that can be read on the page as it is seen. What was cropped
  /// off can only be read on the whole page.
  public var hasBlind: Bool { marks.contains(where: isBlind) }
  public var blind: [Mark] { marks.filter(isBlind) }

  private func isBlind(_ mark: Mark) -> Bool {
    guard let blackout = mark.blackout, blackout.text == nil else { return false }
    return !isTrimmed || !reachesOverCrop(blackout)
  }

  /// Whether a black area reaches over something that was cropped off, now or before the page was laid straight.
  func reachesOverCrop(_ blackout: Blackout) -> Bool {
    mayHaveCutOff && !CGRect(origin: .zero, size: size).insetBy(dx: -2, dy: -2).contains(blackout.area)
  }

  /// The black over such a part that says nothing yet.
  public var blindOverCrop: Set<Mark.ID> {
    Set(everyMark.filter { $0.blackout.map { $0.text == nil && reachesOverCrop($0) } ?? false }.map(\.id))
  }

  /// Black says nothing again, and is read anew. Only what was cropped off before the page was laid straight can't be read
  /// any more, because the picture of it only has what was left. There it goes on saying what is known.
  mutating func forgetWhatWasRead() {
    let isAllThere = picture == nil || original?.trim == nil && (isTrimmed || cutOff.isEmpty)
    everyMark = everyMark.map { mark in
      !isAllThere && mark.blackout.map(reachesOverCrop) == true ? mark : mark.elsewhere
    }
  }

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

extension Mark {
  /// Whether both look the same. What somebody has read under black by now can't be seen.
  public func looksLike(_ other: Mark) -> Bool { self == other || isBlackout && elsewhere == other.elsewhere }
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

extension [FoundWord] {
  /// All of them as one text. Words that stand further apart on a line than a letter is high are in cells of their own,
  /// such as the names over two lines to sign on, or the columns of a table. A tab parts these, and a new line the lines.
  /// Letters that a form has in boxes, one in each, are written as the word that they are.
  public var inCells: String {
    let boxes = signsInBoxes
    var text = ""
    for (index, word) in enumerated() {
      if index > 0 { text += boxes[index] ?? self[index - 1].area.sign(before: word.area) }
      text += word.text
    }
    return text
  }

  /// What comes before each letter that stands in a box behind another one: nothing, or a space if the box between them is
  /// empty or the boxes stand in groups.
  private var signsInBoxes: [Int: String] {
    var signs: [Int: String] = [:]
    var row: [(index: Int, step: CGRect.Step)] = []
    for index in indices.dropFirst() {
      let isLetter = self[index - 1].mayBeInBoxes && self[index].mayBeInBoxes
      if isLetter, let step = self[index - 1].area.step(to: self[index].area) {
        row.append((index, step))
      } else {
        signs.merge(signsInBoxes(of: row)) { $1 }
        row = []
      }
    }
    return signs.merging(signsInBoxes(of: row)) { $1 }
  }

  /// The boxes of a form are as wide as each other, and about twice as wide as a letter is high at the most. The columns
  /// of a table are wider, and can have a single digit in each cell as well: *3 | 1 | 4* is no number.
  private func signsInBoxes(of row: [(index: Int, step: CGRect.Step)]) -> [Int: String] {
    // Now and then two letters are read as one word.
    let single = row.filter { self[$0.index - 1].text.count == 1 && self[$0.index].text.count == 1 }.map(\.step)
    guard single.count > 1, let height = row.map(\.step.height).max() else { return [:] }
    let box = single.map(\.middle).median
    guard box > height * 0.9, box < height * 2.3 else { return [:] }
    // In a heading with room between its letters it is the room that is always the same, and not the way from one to the
    // next.
    func unevenness(_ far: KeyPath<CGRect.Step, CGFloat>) -> CGFloat {
      let usual = single.map { $0[keyPath: far] }.median
      return single.reduce(0) { $0 + Swift.min(abs($1[keyPath: far] - usual), height * 0.5) }
    }
    guard Swift.min(unevenness(\.middle), unevenness(\.start)) <= unevenness(\.gap) + 0.1 else { return [:] }
    var (signs, run): ([Int: String], [Int: String]) = ([:], [:])
    func end() {
      let letters = run.keys.min().map { self[$0 - 1].text + run.keys.map { self[$0].text }.joined() } ?? ""
      // A few digits beside each other say nothing, and are more often points or marks.
      if letters.count > (letters.contains(where: \.isLetter) ? 3 : 4) { signs.merge(run) { $1 } }
      run = [:]
    }
    for (index, step) in row {
      let usual = CGFloat(self[index - 1].text.count + self[index].text.count) / 2 * box
      // Letters stand in the middle of their boxes, or all begin at the same place in them.
      if Swift.min(abs(step.middle - usual), abs(step.start - usual)) < height * 0.25 {
        run[index] = ""
      } else if step.middle > usual, step.middle < usual + box + height * 0.25 {
        run[index] = " "
      } else {
        end()
      }
    }
    end()
    return signs
  }
}

extension [CGFloat] {
  fileprivate var median: CGFloat { isEmpty ? 0 : sorted()[count / 2] }
}

extension FoundWord {
  fileprivate var mayBeInBoxes: Bool { text.count < 3 && text.allSatisfy { $0.isLetter || $0.isNumber } }
}

extension CGRect {
  /// How far it is from one letter to the next on a line.
  fileprivate struct Step {
    var middle: CGFloat
    var start: CGFloat
    var gap: CGFloat
    /// Of the line.
    var height: CGFloat
  }

  /// Nil if the other one isn't further along on the same line. That can run up or down, and then letters are wide.
  fileprivate func step(to next: CGRect) -> Step? {
    if Swift.min(maxY, next.maxY) - Swift.max(minY, next.minY) >= Swift.min(height, next.height) / 2 {
      guard next.midX > midX else { return nil }
      return Step(
        middle: next.midX - midX, start: next.minX - minX, gap: next.minX - maxX,
        height: Swift.max(height, next.height))
    }
    guard width > height, next.width > next.height,
      Swift.min(maxX, next.maxX) - Swift.max(minX, next.minX) >= Swift.min(width, next.width) / 2
    else { return nil }
    return Step(
      middle: abs(next.midY - midY), start: next.midY > midY ? next.minY - minY : maxY - next.maxY,
      gap: next.midY > midY ? next.minY - maxY : minY - next.maxY, height: Swift.max(width, next.width))
  }
}

extension CGRect {
  /// What parts a word from the next one. Lines can run up or down too.
  fileprivate func sign(before next: CGRect) -> String {
    let isLevel = Swift.min(maxY, next.maxY) - Swift.max(minY, next.minY) >= Swift.min(height, next.height) / 2
    let isUpright = Swift.min(maxX, next.maxX) - Swift.max(minX, next.minX) >= Swift.min(width, next.width) / 2
    if isLevel {
      return Swift.max(next.minX - maxX, minX - next.maxX) > Swift.max(height, next.height) * 1.1 ? "\t" : " "
    }
    guard isUpright, height > width, next.height > next.width else { return "\n" }
    return Swift.max(next.minY - maxY, minY - next.maxY) > Swift.max(width, next.width) * 1.1 ? "\t" : " "
  }
}

extension Hidden.Text {
  /// Cells of a table that lie under one black area are parted by a tab, which is for whoever looks for them.
  fileprivate var inOneLine: String { text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
}
