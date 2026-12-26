import CoreGraphics
import Foundation

// Places to sign. A contract, a letter or a certificate asks for nothing else, so the line at its end has to be known by
// what stands around it. A name, a role and a date near a line only say who someone is: the speakers of an evening, the
// author of a foreword and the owner of a house all stand under a line. That someone has to sign there is said by the
// words right above it, by a mark or a word of its own, or by the line of the other side.
extension BlankFinder {
  /// How much is known about a place where someone is named.
  enum Standing {
    /// A caption, a card, the end of a mail. Nobody signs there as far as anyone can tell.
    case caption
    /// Someone may have to sign. Good enough for a person who asks, but not to speak up.
    case likely
    /// Both sides of an agreement have a place, one beside the other, and the text speaks of both of them.
    case sides
    /// Something close to it speaks of signing.
    case clear

    /// No other evidence makes a place surer than this: 79% and 87%.
    var ceiling: Double? {
      switch self {
      case .likely: 1.3
      case .sides: 1.9
      case .caption, .clear: nil
      }
    }
  }

  /// A line or a box with someone's name or role, or with a word or a mark of its own for signing.
  private struct Signer {
    var index: Int
    /// Across the page, from the line up to where the words over it end, or the whole box.
    var area: CGRect
    /// Who is named there: under the line, over it, in front of it or in the box.
    var names: [String] = []
    /// `The seller` or `Guest`, instead of a name or together with one.
    var role: String?
    var isBox = false
    /// Its own words ask for a signature, or there is an X, or `By:`.
    var isAsked = false
    var isTaken = false
    /// More under the line than a name and a role, such as a telephone number.
    var isCard = false
    /// The same name is typed right above the line.
    var isTyped = false
    var isWide = false
    /// Above and below the line: who signs and for whom.
    var hasBoth = false
    /// Named in front of the line: `Chair ____ Date ____`.
    var isInFront = false
    var found: Sureness
  }

  /// What the rest of the page says about signing.
  private struct Signs {
    /// `Rental agreement`, `Receipt`: the title says that it is a paper people sign.
    var isPaper: Bool
    /// `From:` and `Subject:` at the top. Nobody signs a mail by hand.
    var isMail: Bool
    /// `The undersigned promises to pay`: whoever is named below is meant.
    var hasUndersigned: Bool
    /// Where each word of the page stands highest.
    var highest: [String: CGFloat] = [:]
    /// The same for the words of sentences, by how they begin.
    var said: [String: [(word: String, y: CGFloat)]] = [:]
    /// The lines a signature would fit on, by their length.
    var lines: [Int: [Rule]]
    /// Where a date is asked for.
    var asksForDate: [CGRect] = []
    /// Places that are most likely blanks whatever this is about, and those of them that ask something else.
    var blanks: [CGRect] = []
    var questions: [CGRect] = []

    init(_ finder: BlankFinder) {
      let phrases = finder.phrases
      isPaper = phrases.contains { phrase in
        (phrase.size > finder.textSize * 1.25 || phrase.text == phrase.text.uppercased())
          && Signatory.isPaper(phrase.text)
      }
      isMail = Signatory.isMail(phrases.map(\.text))
      hasUndersigned = phrases.contains { Signatory.hasUndersigned($0.text) }
      for phrase in phrases {
        let isSentence = phrase.isRunning || phrase.words.count >= 6
        for word in phrase.words {
          let plain = Asking.plain(word.text).trimmingCharacters(in: .punctuationCharacters)
          highest[plain] = max(highest[plain] ?? word.baseline, word.baseline)
          if isSentence, plain.count >= 4 { said[String(plain.prefix(4)), default: []].append((plain, word.baseline)) }
        }
      }
      lines = Dictionary(grouping: finder.level.filter { (66...384).contains($0.length) }) { Int($0.length / 4) }
      for candidate in finder.candidates {
        let purpose = candidate.label.flatMap { finder.heard.purpose(of: $0.text) }
        if purpose == .date { asksForDate.append(candidate.rect) }
        guard candidate.sureness.sum > 0.8 else { continue }
        blanks.append(candidate.rect)
        if purpose != .date, purpose != .signature, purpose != .name, let label = candidate.label,
          finder.judge(label.text).isClear, !Signatory.isRole(label.text), !label.text.hasSuffix(" by")
        {
          questions.append(candidate.rect)
        }
      }
    }

    func lines(alike length: CGFloat) -> [Rule] {
      (Int(length / 4) - 1...Int(length / 4) + 1).flatMap { lines[$0] ?? [] }.filter { abs($0.length - length) < 4 }
    }

    /// Whether the page speaks of someone further up: the whole name anywhere, or what they are in a sentence.
    func speaks(of signer: Signer) -> Bool {
      let y = signer.area.maxY + 8
      guard signer.names.isEmpty else {
        return signer.names.contains { name in
          name.split(separator: " ").allSatisfy { highest[Asking.plain(String($0)), default: -.infinity] > y }
        }
      }
      let words = Asking.plain(signer.role ?? "").split { !$0.isLetter }.map(String.init)
      return words.contains { word in
        word.count >= 4
          && (said[String(word.prefix(4))] ?? []).contains { other in
            // `Vuokralainen` in `vuokralaiselle`: the ends of words change from place to place.
            let common = zip(word, other.word).prefix { $0 == $1 }.count
            return other.y > y && common >= max(4, min(word.count, other.word.count) * 7 / 10)
          }
      }
    }
  }

  /// Adds what speaks for a signature at each place, and says how sure it can get.
  mutating func weighSigning() throws {
    guard candidates.contains(where: { $0.isRuled || $0.origin == .room || $0.origin == .cell }) else { return }
    let signs = Signs(self)
    var signers: [Signer] = []
    for index in candidates.indices {
      try watch.check()
      let candidate = candidates[index]
      guard candidate.kind != .tick, candidate.kind != .comb else { continue }
      let purpose = candidate.label.flatMap { heard.purpose(of: $0.text) }
      guard purpose == nil || purpose == .signature else { continue }
      let found =
        candidate.isRuled && candidate.lines.count == 1
        ? signer(on: candidate, index, isAsked: purpose == .signature, signs)
        : [.room, .cell].contains(candidate.origin) ? signer(in: candidate, index) : nil
      if let found { signers.append(found) }
    }
    for block in blocks(of: signers) {
      try watch.check()
      judge(block, signs)
    }
    for index in candidates.indices where candidates[index].isSigned { candidates[index].purpose = .signature }
  }

  // MARK: - Who signs together

  /// Places beside each other, and places of the same size not far below each other, are signed together.
  private func blocks(of signers: [Signer]) -> [[Signer]] {
    var blocks: [[Signer]] = []
    for signer in signers.sorted(by: { $0.area.minY > $1.area.minY }) {
      let place = blocks.suffix(24).lastIndex { block in
        block.contains { other in
          let drop = other.area.minY - signer.area.minY
          let isAlike = abs(other.area.width - signer.area.width) < 4 && other.isBox == signer.isBox
          return abs(drop) < 4 || isAlike && drop < 150
        }
      }
      if let place { blocks[place].append(signer) } else { blocks.append([signer]) }
    }
    return blocks
  }

  private mutating func judge(_ block: [Signer], _ signs: Signs) {
    // A page full of names with a line each is a list, however many of them look alike.
    let isList = block.count > 8
    let open = block.filter { !$0.isTaken }
    guard !open.isEmpty else {
      for signer in block { candidates[signer.index].sureness.add(signer.found) }
      return
    }
    let area = block.reduce(CGRect.null) { $0.union($1.area) }
    let statement = statement(above: area)
    let isSignedBeside = block.count > open.count || open.contains { isSigned(beside: $0, signs) }
    let isOwnBeside = block.contains(where: \.isAsked)
    let known = block.map { signs.speaks(of: $0) }
    let isAtEnd =
      signs.blanks.count { $0.minY > area.minY + 30 } > 2 && !signs.blanks.contains { $0.maxY < area.minY - 40 }
    let isPair = block.count == 2 && abs(block[0].area.minY - block[1].area.minY) < 4
    // Three lines with *Tenant* under each: nobody asks for the names of three tenants with that one word under a line.
    let isOfParties =
      block.count > 2
      && block.allSatisfy {
        !$0.isBox && !$0.isInFront && $0.names.isEmpty && $0.role.map(Signatory.isOnlyParty) == true
      }
    let twoSides = isPair && block.allSatisfy { $0.role.map(Signatory.isOneSide) == true }

    for (signer, isKnown) in zip(block, known) {
      var found = signer.found
      if signer.isTaken {
        candidates[signer.index].sureness.add(found)
        continue
      }
      let isDated = signs.asksForDate.contains { date in
        abs(date.minY - signer.area.minY)
          < (overlap(date.minX...date.maxX, signer.area.minX...signer.area.maxX) > 0 ? 60 : 4)
      }
      // What can stand for a place to sign where no word says so. One of these alone can as well be chance.
      var reasons = 0
      if statement.isLetter { reasons += 2 }
      if isKnown { reasons += 2 }
      if twoSides || signer.hasBoth { reasons += 2 }
      if isAtEnd || isDated || signs.hasUndersigned { reasons += 2 }
      if signs.isPaper { reasons += 1 }
      if statement.isDated { reasons += 1 }
      // `Tenant` alone is a side of something, `Lucasta Byrne, lawyer` says what she does.
      if signer.role != nil { reasons += signer.names.isEmpty && !signer.isBox && signs.questions.isEmpty ? 2 : 1 }

      let y = signer.area.minY
      let isBesideQuestion = signs.questions.contains { abs($0.minY - y) < 3 }
      let isAtFoot = y < page.minY + page.height * 0.1
      let isFinished = statement.isNamed && statement.isLetter || signer.isTyped
      let standing: Standing
      if signer.isAsked {
        standing = .clear
      } else if isList || signer.isCard || signs.isMail {
        standing = .caption
      } else if isSignedBeside || isOwnBeside {
        standing = .clear
      } else if isAtFoot || isFinished || statement.isQuotation {
        standing = .caption
      } else if statement.speaksOfSigning {
        standing = .clear
      } else if reasons < 2 || block.count > 2 && !known.allSatisfy(\.self) && !isDated && !isOfParties
        || textGoesOn(below: signer) && !isKnown
      {
        standing = .caption
      } else {
        standing = isPair && (twoSides || known.allSatisfy(\.self)) ? .sides : .likely
      }
      if !signer.isAsked, isBesideQuestion || signer.isWide && standing != .clear { continue }
      // In front of a line and in the corner of a box, `Customer` asks who it is.
      if signer.isInFront && signer.names.isEmpty || signer.isBox, standing == .likely || standing == .caption {
        continue
      }

      if statement.speaksOfSigning { found.add("words that are signed for above it", 1) }
      if isSignedBeside { found.add("someone has signed beside it", 1) }
      if isKnown { found.add("the text speaks of who is named", 0.6) }
      if statement.isLetter { found.add("the end of a letter", 0.5) }
      if block.count == 2 { found.add("a place like it for another", 0.5) }
      if isDated || statement.isDated { found.add("a date with it", 0.4) }
      if isAtEnd { found.add("at the end of a form", 0.4) }
      if signs.isPaper { found.add("a paper that people sign", 0.3) }
      if textGoesOn(below: signer) { found.add("the text goes on below", -0.6) }
      candidates[signer.index].sureness.add(found)
      if standing == .caption {
        // On a form it can still be a question like the others.
        if candidates[signer.index].label.map({ judge($0.text).isClear }) != true {
          candidates[signer.index].sureness.limit("only says who someone is", to: -0.5)
        }
      } else {
        if isOfParties, !signer.isAsked { candidates[signer.index].isNewToSign = true }
        candidates[signer.index].signing = max(1.5, found.sum)
        candidates[signer.index].ceiling = standing.ceiling
      }
    }
    // Where both sides sign, the line beside theirs is one of them whatever it is called, and one that looks the same
    // above them is for the place and the day.
    guard let first = open.first(where: { candidates[$0.index].isSigned }), !first.isBox else { return }
    for index in candidates.indices where candidates[index].isRuled && !candidates[index].isSigned {
      let candidate = candidates[index]
      guard let label = candidate.label, label.side == .below, heard.purpose(of: label.text) == nil,
        !judge(label.text).isClear, abs(candidate.rect.width - first.area.width) < 4, candidate.lines.count == 1,
        abs(candidate.thickness - candidates[first.index].thickness) < 0.2 || isScan
      else { continue }
      let drop = candidate.rect.minY - first.area.minY
      if abs(drop) < 3 {
        candidates[index].sureness.add("beside a line that is signed", 1)
        candidates[index].ceiling = candidates[first.index].ceiling
        candidates[index].signing = 1.5
      } else if (30...120).contains(drop) {
        candidates[index].sureness.add("like a line that is signed", 1.4)
        candidates[index].ceiling = Standing.likely.ceiling
        candidates[index].signing = 1.4
      }
    }
  }

  // MARK: - What is said above

  /// The words that lead up to a place to sign.
  private struct Statement {
    /// `Read and agreed:`, `I confirm that this is true.`, `IN WITNESS WHEREOF`.
    var speaksOfSigning = false
    /// `Yours sincerely`
    var isLetter = false
    /// `Norwood, 14 August 2026`, right above.
    var isDated = false
    /// A name stands between these words and the line, so whoever wrote them is named already.
    var isNamed = false
    var isQuotation = false
  }

  /// Goes up from a block to the first words that aren't a name, a place and a day, or about the block itself.
  private func statement(above area: CGRect) -> Statement {
    var near = statement(above: area, from: area.minX - 10, to: area.maxX + 10)
    guard content.minX < area.minX - 30 else { return near.statement }
    // A line in the middle or at the right has the place and the day at the left margin.
    let wide = statement(above: area, from: content.minX, to: area.maxX + 10)
    near.statement.isDated = near.statement.isDated || wide.statement.isDated
    return near.distance > 120 && wide.distance < near.distance ? wide.statement : near.statement
  }

  private func statement(
    above area: CGRect, from lo: CGFloat, to hi: CGFloat
  ) -> (statement: Statement, distance: CGFloat) {
    var found = Statement()
    let reach = CGRect(x: lo, y: area.maxY + 1, width: hi - lo, height: 190)
    let above = phraseBands.touching(reach).filter {
      $0.baseline > area.maxY - 2 && $0.text.contains(where: \.isLetter)
    }
    .sorted { ($0.baseline.rounded(), $0.rect.minX) < ($1.baseline.rounded(), $1.rect.minX) }
    let known = Bands(candidates.compactMap { $0.label?.rect }) { $0 }
    for (place, phrase) in above.enumerated() where phrase.text.count > 1 {
      let distance = phrase.baseline - area.maxY
      if Signatory.isLetterEnd(phrase.text) {
        found.isLetter = true
        return (found, distance)
      }
      if Signatory.isDay(phrase.text) {
        found.isDated = true
        continue
      }
      // What names another blank isn't said of this one. A heading over its own box is.
      if !phrase.isRunning, known.touching(phrase.rect).contains(phrase.rect), !Signatory.speaksOfSigning(phrase.text) {
        continue
      }
      // `Signed by the parties:` speaks of them, and isn't one of them.
      if Signatory.isPerson(phrase.text) || Signatory.isRole(phrase.text) && !Signatory.headsSignatures(phrase.text) {
        found.isNamed = true
        continue
      }
      if Signatory.isFirm(phrase.text) { continue }
      // The whole paragraph, from its last line up.
      var lines = [phrase]
      for upper in above[(place + 1)...] where lines.count < 12 {
        let last = lines[lines.count - 1]
        let drop = upper.baseline - last.baseline
        // The boxes around words on a scan are only as high as their letters.
        if drop > last.size * (isScan ? 2.5 : 1.9) { break }
        if drop > last.size * 0.5,
          abs(upper.rect.minX - last.rect.minX) < 4 || abs(upper.rect.midX - last.rect.midX) < 4
        {
          lines.append(upper)
        }
      }
      let text = lines.reversed().map(\.text).joined(separator: " ")
      found.speaksOfSigning = Signatory.speaksOfSigning(text)
      // `“Short sentences,” says the lawyer.` is an article, whoever is named below it.
      found.isQuotation =
        text.contains(where: { "“”\"»«„".contains($0) }) || phrase.size > textSize * (isScan ? 1.7 : 1.3)
      return (found, distance)
    }
    return (found, .infinity)
  }

  /// A letter doesn't end with a name that has a whole paragraph below it.
  private func textGoesOn(below signer: Signer) -> Bool {
    let below = CGRect(
      x: signer.area.minX, y: page.minY, width: signer.area.width, height: max(0, signer.area.minY - 12 - page.minY))
    return phraseBands.touching(below).contains {
      $0.isRunning && $0.size > textSize * 0.9 && $0.baseline < signer.area.minY - 12
    }
  }

  // MARK: - Lines

  /// A line of its own with a person under it or over it. `isAsked` means that its words ask for a signature.
  private func signer(on candidate: Candidate, _ index: Int, isAsked: Bool, _ signs: Signs) -> Signer? {
    let line = candidate.lines[0]
    let length = line.hi - line.lo
    var front = candidate.label.flatMap { $0.side == .left ? $0.text : nil }
    // `________ (Owner)`, but not `between ________ (the owner) and …`.
    if front == nil, let label = candidate.label, label.side == .right, !Signatory.isSeal(label.text) {
      let before = CGRect(x: line.lo - 30, y: line.y, width: 28, height: 6)
      guard wordBands.touching(before).allSatisfy({ Signatory.marks.contains($0.text) }) else { return nil }
      front = label.text
    }
    let isBy = front.map(Signatory.isBy) ?? false
    let hasMark = wordBands.touching(CGRect(x: line.lo - 34, y: line.y, width: 33, height: 8)).contains {
      $0.rect.maxX <= line.lo + 1 && Signatory.marks.contains($0.text)
    }
    // Behind the line stands where the seal goes.
    let hasSeal = wordBands.touching(CGRect(x: line.hi, y: line.y, width: 24, height: 6)).contains {
      Signatory.isSeal($0.text)
    }
    let isOwn = isAsked || isBy || hasMark || hasSeal
    // Nobody signs on the edge of the paper. Words in front of a line say what it is for, unless it is who signs.
    guard line.lo > page.minX + 12, line.hi < page.maxX - 12, length >= 70, length <= 380 || length < page.width * 0.85
    else { return nil }
    let under = captions(below: candidate)
    let above = words(above: candidate)
    // `Signed by the parties:` is said of every line under it, and names nobody.
    let over = above.flatMap { isHeading($0, of: candidate) && !Signatory.headsSignatures($0.text) ? $0 : nil }
    var signer = Signer(
      index: index, area: CGRect(x: line.lo, y: line.y, width: length, height: 1), isAsked: isOwn,
      isWide: length >= max(contentWidth * 0.72, page.width * 0.42),
      found: Sureness("who signs is named", 0))
    let captions = front.map { [$0] } ?? under.map(\.text)
    signer.names = captions.filter(Signatory.isPerson).map(Signatory.bare)
    signer.role = captions.first(where: Signatory.isRole)
    signer.isCard = under.contains { phrase in
      // A town, a firm or what someone bakes: more than it takes to know who signs.
      Signatory.isContact(phrase.text) || Signatory.isFirm(phrase.text)
        || under.count > 1 && !Signatory.isPerson(phrase.text) && !Signatory.isRole(phrase.text)
    }
    if let over, front == nil {
      let isPerson = Signatory.isPerson(over.text)
      signer.isTyped = isPerson && signer.names.contains(Signatory.bare(over.text))
      if isPerson || Signatory.isRole(over.text) || Signatory.isOneSide(over.text) {
        signer.hasBoth = !under.isEmpty && !isPerson
        if isPerson { signer.names.append(Signatory.bare(over.text)) } else { signer.role = over.text }
        signer.area.size.height = over.rect.maxY - line.y
      }
    }
    if front == nil, signer.names.isEmpty, signer.role == nil, let caption = under.first, under.count == 1,
      caption.words.count <= 4, judge(caption.text).weight < 1.3
    {
      // `Beekeeper`: nobody could list everyone who signs, but the text may speak of them.
      signer.role = caption.text
      guard isOwn || signs.speaks(of: signer) else { return nil }
    }
    guard isOwn || !signer.names.isEmpty || signer.role != nil else { return nil }
    // In front of a line a name is enough to ask for something, but only with a date to go with it for a signature.
    signer.isInFront = front != nil && !isOwn
    if signer.isInFront, !signs.asksForDate.contains(where: { abs($0.minY - line.y) < 4 && $0.minX > line.hi }) {
      return nil
    }

    signer.found.add("a name with it", signer.names.isEmpty ? 0 : 0.7)
    signer.found.add("what they are", signer.role == nil ? 0 : 0.7)
    if hasMark { signer.found.add("a mark where to sign", 1.5) }
    if isBy { signer.found.add("signed by someone for a firm", 1.5) }
    if hasSeal { signer.found.add("a place for a seal beside it", 1.5) }
    // `E. Whitlock` in a script on the line and `Edith Whitlock` in print below it.
    if (over == nil || above.map { $0.size > textSize * 1.15 } == true) && isNamedTwice(line)
      || isSigned(above: line, below: over)
    {
      signer.isTaken = true
      signer.found.add("already signed", -6)
    }
    let room = clearance(above: Rule(lo: line.lo, hi: line.hi, near: line.y, far: line.y), from: line.lo, to: line.hi)
    if room >= 24 { signer.found.add("room for a signature", 0.4) }
    if let above, above.size > textSize * 1.3 || above.text.last == "”" {
      signer.found.add("under a quotation or a title", -1.5)
    }
    return signer
  }

  /// A box or a cell with someone's name or role in its corner, or with words that ask for a signature.
  private func signer(in candidate: Candidate, _ index: Int) -> Signer? {
    let rect = candidate.frame ?? candidate.rect
    guard let label = candidate.label, rect.height >= 22, label.side != .left, label.side != .right else { return nil }
    let isAsked = heard.purpose(of: label.text) == .signature
    let isRole = Signatory.isRole(label.text)
    guard isAsked || isRole || Signatory.isPerson(label.text) else { return nil }
    // The heading of a column says it for every row, so it says nothing about this one.
    if isAsked, candidate.origin == .cell { return nil }
    var signer = Signer(
      index: index, area: rect.union(label.rect), isBox: true, isAsked: isAsked,
      found: Sureness("who signs is named", isRole ? 0.8 : 0))
    if isRole { signer.role = label.text } else { signer.names = [Signatory.bare(label.text)] }
    return signer
  }

  /// A name set further below its line than other captions, or the words over a line.
  func signer(at candidate: Candidate) -> Label? {
    guard candidate.isRuled, candidate.lines.count == 1, candidate.kind != .comb else { return nil }
    func isSomeone(_ phrase: Phrase) -> Bool { Signatory.isPerson(phrase.text) || Signatory.isRole(phrase.text) }
    if let name = captions(below: candidate).first(where: isSomeone) {
      return Label(text: name.text, side: .below, rect: name.rect, size: name.size)
    }
    guard let above = words(above: candidate), isHeading(above, of: candidate), isSomeone(above) else { return nil }
    return Label(text: above.text, side: .above, rect: above.rect, size: above.size)
  }

  // MARK: - What stands around a line

  /// Up to three short lines of print right below, starting where the line does or centred under it.
  func captions(below candidate: Candidate) -> [Phrase] {
    let line = candidate.lines[0]
    let area = CGRect(x: line.lo - 8, y: line.y - 52, width: line.hi - line.lo + 16, height: 52)
    let near = phraseBands.touching(area).filter { phrase in
      phrase.baseline < line.y - 2 && phrase.text.count <= 60 && phrase.size <= max(9.5, textSize * 1.2)
        && phrase.rect.width <= (line.hi - line.lo) * 1.3
        && (abs(phrase.rect.minX - line.lo) < 8 || abs(phrase.rect.midX - (line.lo + line.hi) / 2) < 8)
        && !isBoxed(phrase, apartFrom: candidate)
    }.sorted { $0.baseline > $1.baseline }
    var found: [Phrase] = []
    var last = line.y
    for phrase in near.prefix(3) {
      guard last - phrase.baseline < phrase.size * (found.isEmpty ? 3 : 1.8) else { break }
      found.append(phrase)
      last = phrase.baseline
    }
    return found
  }

  /// The nearest words above a line.
  private func words(above candidate: Candidate) -> Phrase? {
    let line = candidate.lines[0]
    return phraseBands.touching(CGRect(x: line.lo, y: line.y + 2, width: line.hi - line.lo, height: 80))
      .filter { $0.baseline > line.y + 4 }.min { $0.baseline < $1.baseline }
  }

  /// Whether words above a line are set to match it, with room between for writing.
  private func isHeading(_ words: Phrase, of candidate: Candidate) -> Bool {
    let line = candidate.lines[0]
    guard words.baseline > line.y + 14, !words.isRunning,
      abs(words.rect.minX - line.lo) < 8 || abs(words.rect.midX - (line.lo + line.hi) / 2) < 8,
      !isBoxed(words, apartFrom: candidate)
    else { return false }
    // Right below another line they belong to that one.
    let top = CGRect(x: words.rect.minX, y: words.rect.maxY - 2, width: words.rect.width, height: words.size)
    return levelBands.touching(top).isEmpty
  }

  /// Words in a box of their own, with a line that only leads from one box to the next.
  private func isBoxed(_ words: Phrase, apartFrom candidate: Candidate) -> Bool {
    (closedBoxes.touching(words.rect) + fillBands.touching(words.rect)).contains {
      $0.contains(words.rect.middle) && !$0.insetBy(dx: -2, dy: -2).contains(candidate.rect.middle)
    }
  }

  /// Whether a line just like this one, right beside it, is signed already.
  private func isSigned(beside signer: Signer, _ signs: Signs) -> Bool {
    guard !signer.isBox else { return false }
    let area = signer.area
    return signs.lines(alike: area.width).contains { other in
      let line = Candidate.Line(lo: other.lo, hi: other.hi, y: other.far)
      return abs(other.across - area.minY) < 3 && overlap(other.along, area.minX...area.maxX) == 0
        && (isSigned(above: line, below: nil) || isNamedTwice(line))
    }
  }

  /// Whether the same name stands on a line, set in a script, and in print below it.
  private func isNamedTwice(_ line: Candidate.Line) -> Bool {
    let area = CGRect(x: line.lo, y: line.y + 2, width: line.hi - line.lo, height: 38)
    let over = phraseBands.touching(area).filter { $0.baseline > line.y + 1 && $0.baseline < line.y + 30 }
    guard let written = over.min(by: { $0.baseline < $1.baseline }) else { return false }
    let below = CGRect(x: line.lo - 4, y: line.y - 24, width: line.hi - line.lo + 8, height: 22)
    return phraseBands.touching(below).contains { name in
      name.baseline < line.y - 2 && Signatory.isPerson(name.text)
        && written.words.contains { $0.text.count > 2 && name.text.contains($0.text) }
    }
  }

  /// Whether there is ink above a line that isn't print: a signature seldom touches its line.
  private func isSigned(above line: Candidate.Line, below heading: Phrase?) -> Bool {
    var area = CGRect(x: line.lo + 2, y: line.y + 3, width: line.hi - line.lo - 4, height: 31)
    // Up to the next thing printed there.
    let ends =
      levelBands.touching(area).filter { $0.length > 30 && !isStroke($0) }.map(\.near)
      + (closedBoxes.touching(area) + fillBands.touching(area)).filter { $0.minY > line.y }.map(\.minY)
      + (heading.map { [$0.rect.minY] } ?? [])
    area.size.height = min(31, (ends.min() ?? .infinity) - 1.5 - area.minY)
    guard area.height > 4, let ink = picture.look(at: area)?.ink else { return false }
    let words = wordBands.touching(area).reduce(0) { $0 + $1.rect.overlap(with: area) }
    let walls = uprightBands.touching(area).filter { $0.length > 28 }.reduce(0) {
      $0 + ($1.thickness + 1) * area.height
    }
    return ink * area.area > 12 + words * 0.5 + walls
  }
}

/// Who signs, and after what words, in the languages papers are most often printed in, without accents.
enum Signatory {
  /// `Dr Ines Caldeira`, `Harold J. Whitcomb, Principal`, `Mr and Mrs Olsen`. Headings can look the same, so this
  /// alone says little.
  static func isPerson(_ text: String) -> Bool {
    let (words, hasTitle) = names(in: text)
    guard (hasTitle ? 1...4 : 2...4).contains(words.count), !isFirm(text),
      Asking(words.joined(separator: " ")).weight < 0.8,
      !isRole(text.lowercased()) || text.contains(",")
    else { return false }
    return words.enumerated().allSatisfy { place, word in
      if place > 0, place < words.count - 1, particles.contains(word.lowercased()) { return true }
      guard (word.hasPrefix("d’") || word.hasPrefix("d'") ? word.dropFirst(2) : word[...]).first?.isUppercase == true
      else { return false }
      return word.allSatisfy { $0.isLetter || "'’-.".contains($0) } && (word.count > 1 || place < words.count - 1)
    }
  }

  /// `Holm Parcels Ltd`, `The Norwood Rowing Club`: nobody of that name can sign.
  static func isFirm(_ text: String) -> Bool {
    let words = Asking.plain(text).split { !$0.isLetter }.map(String.init)
    return words.count > 1 && words.count <= 8 && words.contains(where: firms.contains)
  }

  /// A name without title and role.
  static func bare(_ text: String) -> String { names(in: text).words.joined(separator: " ") }

  private static func names(in text: String) -> (words: [String], hasTitle: Bool) {
    let name = text.split(separator: ":").last?.split(whereSeparator: { ",()".contains($0) }).first ?? ""
    let all = name.split(separator: " ").map(String.init)
    let words = all.filter { !titles.contains($0.lowercased().trimmingCharacters(in: .punctuationCharacters)) }
    let isCouple =
      words.count < all.count && words.first.map { ["and", "&", "und", "et", "y", "e"].contains($0) } == true
    return (isCouple ? Array(words.dropFirst()) : words, words.count < all.count)
  }

  /// `The owner`, `Le propriétaire`, `Für den Verein`: whoever it is, one of the two sides.
  static func isOneSide(_ text: String) -> Bool {
    var words = Asking.plain(text).split { !$0.isLetter }.map(String.init)
    if words.count > 2, ["for", "fur", "pour", "per", "por", "para", "pela", "voor"].contains(words[0]) {
      words.removeFirst()
    }
    return words.count == 2
      && ["the", "der", "die", "den", "das", "le", "la", "l", "el", "il", "lo", "de", "het", "o", "a"].contains(
        words[0])
  }

  /// `The tenant`, `For the buyer`, `Head of People`, but not `Name of the tenant`.
  static func isRole(_ text: String) -> Bool {
    let words = Asking.plain(text).split { !$0.isLetter }.map(String.init)
    guard words.count <= 7, details.isDisjoint(with: words), words.count <= 3 || text.last != "." else { return false }
    return words.contains { word in
      roles.contains(word) || endings.contains { word.hasSuffix($0) && roles.contains(String(word.dropLast($0.count))) }
    }
  }

  /// `By: ____`, below the name of a firm.
  static func isBy(_ text: String) -> Bool { ["by", "per", "ppa", "i.a", "i.v"].contains(Asking.plain(tidy(text))) }
  private static func tidy(_ text: String) -> String { text.trimmingCharacters(in: CharacterSet(charactersIn: " .:")) }

  static func isYear(_ word: String) -> Bool {
    word.utf8.count == 4 && (word.hasPrefix("19") || word.hasPrefix("20")) && Int(word) != nil
  }

  /// An X in front of a line, however it is drawn.
  static let marks: Set<String> = ["X", "x", "×", "✕", "✖", "✗", "✘", "☓", "X:", "►", "▶", "➤"]

  /// `(SEAL)` and `(L.S.)` behind a line say what goes beside the name, not whose it is.
  static func isSeal(_ text: String) -> Bool {
    ["seal", "ls", "stamp", "stempel", "siegel", "cachet", "sceau", "timbro", "sello", "carimbo", "pieczec"].contains(
      Asking.plain(text).filter(\.isLetter))
  }

  /// `Norwood, 14 August 2026`, and nothing more.
  static func isDay(_ text: String) -> Bool {
    let parts = text.split { $0 == " " || $0 == "," || $0 == "/" }.map {
      $0.trimmingCharacters(in: .punctuationCharacters)
    }
    return parts.count <= 7 && parts.contains(where: isYear) && parts.contains { (1...31).contains(Int($0) ?? 0) }
  }

  /// A telephone number, an address on the net, or a day that is already there.
  static func isContact(_ text: String) -> Bool {
    text.count(where: \.isNumber) >= 5 || ["@", "www.", "http", " | "].contains { text.contains($0) }
  }

  /// `Yours sincerely`, and the long way round in French.
  static func isLetterEnd(_ text: String) -> Bool {
    let words = Asking.plain(text).split { !$0.isLetter }.map(String.init)
    return words.count <= 6 && words.contains(where: letterEnds.contains)
      || words.count <= 24 && words.contains("salutations")
  }

  /// `From:`, `To:` and `Subject:` below each other, or the words over an answer: `Marcus Vale wrote:`.
  static func isMail(_ phrases: [String]) -> Bool {
    if phrases.contains(where: {
      $0.count < 120 && Asking.plain($0).contains(/\b(wrote|schrieb|ecrit|escribio|ha scritto|escreveu|schreef)\s?:$/)
    }) {
      return true
    }
    let heads = Set(
      phrases.compactMap { phrase -> String? in
        guard let colon = phrase.firstIndex(of: ":"), phrase.distance(from: phrase.startIndex, to: colon) <= 12 else {
          return nil
        }
        return Asking.plain(phrase[..<colon].trimmingCharacters(in: .whitespaces))
      })
    return !heads.isDisjoint(with: mailSubjects) && !heads.isDisjoint(with: mailNames)
  }

  /// Any word about signing, for tables that go round.
  static func mentionsSigning(_ text: String) -> Bool {
    Asking.plain(text).split { !$0.isLetter }.contains { word in
      [
        "sign", "signs", "signature", "signatures", "unterschrift", "unterschriften", "unterschreiben", "unterschreibt",
        "signer", "signe", "firmar", "firman", "firmare", "podpisy",
      ].contains(word)
    }
  }

  static func hasUndersigned(_ text: String) -> Bool {
    let plain = Asking.plain(text)
    return undersigned.contains { plain.contains($0) }
  }

  /// `Signed by the parties:` and `Signatures of the tenants` head all the lines under them.
  static func headsSignatures(_ text: String) -> Bool {
    let first = Asking.plain(text).split { !$0.isLetter }.first.map(String.init) ?? ""
    return speaksOfSigning(text)
      && [
        "signed", "signatures", "unterschrieben", "unterschriften", "signe", "firmado", "firmas", "firmato", "firme",
        "getekend", "assinado", "podpisy",
      ].contains(first)
  }

  /// Whether the words above a place to sign are what is signed for. `Approved as a correct record`, `I agree that …`
  /// and `Both sides confirm this` are. `We have agreed on a new home` only tells something.
  static func speaksOfSigning(_ text: String) -> Bool {
    let plain = Asking.plain(text.trimmingCharacters(in: .whitespaces))
    if formulas.contains(where: plain.contains) || hasUndersigned(plain) { return true }
    if ["fait a ", "fait le ", "fait en "].contains(where: plain.hasPrefix) { return true }
    let sentences = plain.split { ".!?;".contains($0) }.map { sentence in
      sentence.split { !$0.isLetter }.map(String.init)
    }.filter { !$0.isEmpty }
    guard let last = sentences.last else { return false }
    // `Read and agreed:` has nobody in front who did it.
    let start = last.drop { beforeAgreed.contains($0) }
    if last.count <= 12, let first = start.first, agreed.contains(first) { return true }
    if last.count <= 4, last.contains(where: ["signatures", "unterschriften", "firmas", "firme", "podpisy"].contains) {
      return true
    }
    return sentences.contains { words in
      words.indices.contains { place in
        if promisesAlone.contains(words[place]) { return true }
        guard promises.contains(words[place]) else { return false }
        // `I agree with everybody who says …` is an opinion.
        if place + 2 < words.count, words[place + 1] == "with",
          !["the", "this", "these", "it"].contains(words[place + 2])
        {
          return false
        }
        if place > 0, ["to", "not", "would", "could", "might", "will", "if"].contains(words[place - 1]) {
          return false
        }
        // Whoever was named last before it is who promises. `Both sides` stand right in front of it.
        guard
          let who = words[..<place].lastIndex(where: {
            speakers.contains($0) || sides.contains($0) || otherSubjects.contains($0)
          })
        else { return false }
        return speakers.contains(words[who]) && place - who <= 8 || sides.contains(words[who]) && place - who <= 2
      }
    }
  }

  /// `Arbeitsvertrag`, `LOAN AGREEMENT`, `Certificate of attendance`, but not `Contract Law Day`.
  static func isPaper(_ text: String) -> Bool {
    let parts = Asking.plain(text).split(separator: " ").map(String.init)
    return parts.indices.contains { place in
      let word = parts[place].trimmingCharacters(in: .punctuationCharacters)
      guard papers.contains(where: { word.hasSuffix($0) }) else { return false }
      // `How to read a contract` speaks of one.
      if place > 0, ["a", "an", "your", "ein", "eine", "einen", "un", "une", "una"].contains(parts[place - 1]) {
        return false
      }
      guard place + 1 < parts.count, word.count == parts[place].count else { return true }
      let next = parts[place + 1]
      return afterPaper.contains(next) || next.first?.isLetter != true
    }
  }

  private static let papers = words(
    """
    agreement contract lease minutes certificate declaration consent attorney permission receipt waiver release
    vertrag vereinbarung vollmacht protokoll bescheinigung erklarung einwilligung quittung urkunde
    contrat bail convention procuration attestation autorisation consentement recu contrato acuerdo acta certificado
    autorizacion consentimiento recibo contratto accordo verbale certificato autorizzazione ricevuta overeenkomst
    verklaring machtiging umowa zaswiadczenie upowaznienie acordo declaracao avtal avtale fullmakt fullmagt
    """)
  private static let titles: Set<String> = [
    "dr", "mr", "mrs", "ms", "miss", "prof", "professor", "herr", "frau", "m", "mme", "mlle", "sr", "sra", "ing",
    "dipl",
    "fdo", "gez", "sig", "dott", "rev", "sir",
  ]
  private static let firms = words(
    """
    ltd limited inc llc llp corp corporation company plc gmbh kg ohg sarl srl spa bv nv oy aps
    club society association museum school college university church library bank council
    verein gesellschaft verband schule universitat kirche bibliothek amt societe ecole mairie musee
    """)
  private static let particles: Set<String> = [
    "de", "del", "della", "der", "den", "di", "da", "dos", "du", "la", "le", "van", "von", "zu", "ten", "ter", "bin",
    "al", "el", "y", "e", "af", "av",
  ]

  private static let endings = ["s", "es", "e", "in", "a", "n"]
  /// What is asked about someone.
  private static let details: Set<String> = [
    "name", "names", "nom", "nome", "naam", "nombre", "nazwisko", "address", "adresse", "anschrift", "phone",
    "telephone",
    "telefon", "number", "no", "nr", "numero", "nummer", "email", "mail", "age", "id", "title", "type",
  ]

  private static let roles = words(
    """
    tenant landlord lessor lessee owner buyer seller purchaser vendor lender borrower employer employee contractor client
    customer supplier witness principal agent guest host caretaker member chair chairman chairwoman chairperson president
    secretary treasurer director manager supervisor leader head officer trustee partner founder parent guardian carer
    student pupil teacher trainer instructor applicant participant patient doctor physician engineer technician inspector
    driver sender recipient receiver proprietor donor claimant insured notary lawyer attorney solicitor representative signatory
    mother father executor coach mayor headteacher dean auditor accountant cashier party parties foreman baker workshop master
    mieter vermieter kaufer verkaufer arbeitgeber arbeitnehmer auftraggeber auftragnehmer zeuge zeugin vorsitzende
    schriftfuhrer kassenwart geschaftsfuhrer leiter leiterin inhaber vollmachtgeber bevollmachtigte darlehensgeber
    darlehensnehmer kunde kundin erziehungsberechtigte eltern teilnehmer antragsteller ausbilder prufer hausmeister
    bailleur locataire vendeur acheteur employeur salarie preteur emprunteur temoin presidente secretaire tresorier
    proprietaire directeur directrice gerant mandant mandataire representant tuteur
    propietario arrendador arrendatario vendedor comprador trabajador empleador testigo presidente secretario tesorero gerente
    cliente prestamista prestatario representante
    proprietario locatore conduttore venditore acquirente compratore datore lavoratore testimone segretario tesoriere direttore
    huurder verhuurder koper verkoper werkgever werknemer getuige voorzitter secretaris penningmeester opdrachtgever
    najemca wynajmujacy sprzedajacy kupujacy pracodawca pracownik swiadek inquilino senhorio testemunha
    """)
  private static let afterPaper = words(
    "of for between about on to and with by der des uber zur zum fur zwischen de du d pour entre par del para con di per tra van voor"
  )

  private static let letterEnds = words(
    """
    sincerely faithfully regards truly cordially grussen grusse gruss hochachtungsvoll salutations cordialement
    sincerement atentamente saludo saludos saluti distinti hoogachtend groet groeten atenciosamente cumprimentos
    halsningar halsning hilsen hilsener pozdrawiam powazaniem
    """)
  private static let mailSubjects = words(
    "subject re betreff objet asunto oggetto onderwerp assunto emne amne temat aihe")
  private static let mailNames = words(
    "from to sent von an gesendet de a envoye para enviado da inviato van aan verzonden fra til od do")

  private static let undersigned = [
    "undersigned", "unterzeichner", "unterzeichnende", "unterzeichnete", "soussign", "abajo firmante", "sottoscritt",
    "ondergetekende", "abaixo assinad", "podpisan", "undertecknad", "undertegnede", "allekirjoittan", "alulirott",
  ]
  private static let formulas = [
    "witness whereof", "agreed and accepted", "by signing", "sign below", "sign here", "signs here", "please sign",
    "signed by both", "signed by the", "zu urkund", "bitte unterschreiben", "lu et approuve", "bon pour accord",
    "foi de quoi", "deux exemplaires", "exemplaires originaux", "signer ci", "prueba de conformidad",
    "leido y conforme", "firme aqui", "letto, confermato", "letto e", "gelezen en",
  ]
  /// What can stand in front of `agreed` without saying who did it.
  private static let beforeAgreed = words(
    "read and seen checked examined duly hereby understood the above is & gelesen und geprufte lu et leido y letto e gelezen en"
  )
  private static let agreed = words(
    """
    agreed accepted approved signed confirmed acknowledged certified witnessed einverstanden genehmigt anerkannt
    angenommen unterschrieben bestatigt approuve accepte signe certifie conforme aceptado aprobado firmado accettato
    approvato firmato akkoord getekend goedgekeurd aceito aprovado assinado
    """)
  /// What someone does by saying it.
  private static let promises = words(
    """
    agree accept confirm certify declare acknowledge consent authorise authorize undertake promise guarantee approve
    swear affirm sign allow permit bestatigen erklaren versichern einverstanden unterschreiben certifie certifions atteste declare
    declarons accepte acceptons confirme confirmons autorise approuve reconnais engage confirman aceptan firman declaran
    confermano accettano dichiarano firmano
    """)
  /// The same where the word itself says that it is `I`.
  private static let promisesAlone = words(
    """
    bestatige erklare versichere bevollmachtige ermachtige verpflichte certifico declaro acepto confirmo autorizo
    dichiaro accetto confermo autorizzo delego aceito verklaar bevestig machtig oswiadczam potwierdzam upowazniam
    """)
  private static let speakers = words("i we ich wir je j nous yo nosotros eu nos io noi ik wij jag vi jeg")
  private static let sides = words("both sides parties party beide seiten parteien deux ambas partes parti partijen")
  private static let otherSubjects = words(
    "you he she they it who sie er ihr il elle ils elles vous on who people everybody nobody somebody")

  private static func words(_ text: String) -> Set<String> {
    Set(text.split(whereSeparator: \.isWhitespace).map(String.init))
  }
}
