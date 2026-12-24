import Foundation
import MarginCore

/// What to look for because of what was blacked out: every name, number and address in it, piece by piece.
///
/// Whatever somebody covered is looked for, and only words that everybody uses need company. *Ellis* is in no dictionary
/// and says who it is by itself. *Grace* and *Young* are words of the language, so they count together, in either order.
/// *Tenant* and *Date of birth* stand on every form and are never looked for: `LabelWords` knows them. It goes by the
/// words alone, and never by which pages somebody has looked at.
///
/// If it is wrong, it should be wrong on the side of asking.
@MainActor
enum Telling {
  /// Whether it is somebody's name and nothing else, also *Eric Holder* and *Terry Gross*, whose families are called like
  /// what forms ask for.
  static func isName(_ text: String) -> Bool {
    CoveredPiece.all(of: text, isTyped: false).allSatisfy { piece in
      piece.word.map { word in
        (word.isLarge || EverydayNames.particles.contains(word.plain))
          && !(word.isLabel && EverydayNames.beforePeople.contains(word.small))
      } == true
    } && words(in: text).contains { !$0.parts.isEmpty }
  }

  /// What has to be looked for because of each text. There can be thousands, so the main thread is let go in between.
  static func words(in texts: [Hidden.Text]) async -> [Hidden.Text: [Hidden.Word]] {
    var all: [Hidden.Text: [Hidden.Word]] = [:]
    var begun = ContinuousClock.now
    for text in texts {
      all[text] = words(in: text.text, isTyped: text.isTyped)
      guard begun.duration(to: .now) > .milliseconds(4) else { continue }
      await Task.yield()
      begun = .now
    }
    return all
  }

  /// The same at once, for a few.
  static func wordsNow(in texts: [Hidden.Text]) -> [Hidden.Text: [Hidden.Word]] {
    Dictionary(texts.map { ($0, words(in: $0.text, isTyped: $0.isTyped)) }, uniquingKeysWith: { first, _ in first })
  }

  /// - Parameter isTyped: Somebody wrote it here, where nobody minds capitals.
  static func words(in text: String, isTyped: Bool = false) -> [Hidden.Word] {
    let cells = cells(of: text).map { CoveredPiece.all(of: $0, isTyped: isTyped) }
    let isOnly = cells.reduce(0) { $0 + $1.count } == 1
    let found = cells.map { pieces(of: $0, isOnly: isOnly) }
    let isNothing = found.allSatisfy(\.isEmpty)
    let all = zip(cells, found).flatMap { cell, found in
      found.map(\.word) + rest(of: cell, besides: found.map(\.range), isAll: isNothing)
    }
    let people = people(in: zip(cells, found).flatMap { cell, found in found.map { ($0, cell) } })
      .map { (parts: $0, whole: words(in: $0.map(\.text).joined(separator: " "), isTyped: isTyped)) }
      .filter { !$0.whole.isEmpty }
    return all.filter { word in !people.contains { $0.parts.contains(word) } } + people.flatMap(\.whole)
  }

  /// Each cell of a table is a text of its own, and a label belongs to what stands in the next one: *Last name | Hill*.
  private static func cells(of text: String) -> [String] {
    text.split(separator: "\t").reduce(into: []) { cells, cell in
      let last = cells.last?.split { !$0.isLetter }.last.map { EverydayNames.asking.contains($0.lowercased()) }
      if last == true { cells[cells.count - 1] += ": " + cell } else { cells.append(String(cell)) }
    }
  }

  /// *First name: Grace* and *Last name: Hill* are one person, beside each other or in two boxes. Each of them has the
  /// first name before the family name.
  private static func people(in found: [(piece: Piece, cell: [CoveredPiece])]) -> [[Hidden.Word]] {
    var (people, before): ([[Hidden.Word]], (word: Hidden.Word, isFirst: Bool)?) = ([], nil)
    for (piece, cell) in found where piece.range.count == 1 {
      let label = cell[..<piece.range.lowerBound].suffix(2).compactMap(\.word).filter { !$0.small.hasPrefix("name") }
      guard isAsked(piece.range, in: cell), let label = label.last?.small else { continue }
      let isFirst = EverydayNames.beforeFirst.contains(label)
      guard isFirst || EverydayNames.beforeFamily.contains(label) else { continue }
      if let one = before, one.isFirst != isFirst {
        people.append(isFirst ? [piece.word, one.word] : [one.word, piece.word])
        before = nil
      } else {
        before = (piece.word, isFirst)
      }
    }
    return people
  }

  /// Whether the label before it says that a single word is a name, whatever else it means: *Last name: Hill*.
  private static func isAsked(_ run: Range<Int>, in pieces: [CoveredPiece]) -> Bool {
    run.count == 1 && run.lowerBound > 0
      && pieces[run.lowerBound - 1].word.map { EverydayNames.asking.contains($0.small) } == true
  }

  /// What is worth looking for by itself, and where it stands.
  private typealias Piece = (range: Range<Int>, word: Hidden.Word)

  private static func pieces(of cell: [CoveredPiece], isOnly: Bool) -> [Piece] {
    let whole = SaidDate.places(in: cell.map { String($0.raw) }) + wideNames(in: cell)
    var rest = cell
    for index in whole.flatMap(\.range) { rest[index] = CoveredPiece(raw: "", gap: "", kind: .sign) }
    let streets = streets(in: rest)
    let names = names(in: rest, isOnly: isOnly, streets: streets)
    // *48 Ridge Road* is found as a name already, and *Ridge Road* by itself too.
    let standing = streets.filter { street in
      !names.contains { $0.range.count > 1 && $0.range.contains(street.number) && street.range.contains($0.range) }
    }
    return whole + addresses(in: rest) + numbers(in: rest, isOnly: isOnly) + names
      + standing.map { street in
        let ways = street.ways.map { text(of: $0, in: rest) }
        return (street.range, Hidden.Word(ways[0], ways: [], others: ways))
      }
  }

  // MARK: As it stands

  /// Nothing that was covered is looked for nowhere: what no piece came out of is looked for as it stands, *12 High Street*
  /// and *breast cancer*. Labels say nothing, nor does a single word that everybody uses, nor letters without a word, as in
  /// *I N V O I C E*. Beside something else only a number with its words counts, or each *Room 12* would.
  ///
  /// - Parameter isAll: Whether nothing came out of any of it.
  private static func rest(
    of pieces: [CoveredPiece], besides found: [Range<Int>], isAll: Bool
  ) -> [Hidden.Word] {
    func words(_ range: Range<Int>) -> [CoveredWord] { pieces[range].compactMap(\.word).filter { !$0.isJoining } }
    func isNumbered(_ range: Range<Int>) -> Bool { pieces[range].contains(where: \.isNumber) }
    func isSaying(_ range: Range<Int>) -> Bool {
      isAll && words(range).count > 1
        && words(range).contains { $0.plain.count > 1 && !$0.mayBeLabel && !$0.isTitle }
    }
    var ranges = runs(in: pieces, partedAt: { isParted($0, in: pieces) }) { _ in true }.filter { part in
      !found.contains { $0.overlaps(part) }
        && (isNumbered(part) && pieces[part].count { $0.word != nil } > 1 || isSaying(part))
    }
    if ranges.isEmpty, isAll {
      // *Rent: 850 Euro* is written *a rent of 850 Euro* elsewhere.
      let answer = pieces.indices.last { pieces[$0].gap.contains(":") } ?? 0
      ranges =
        [answer..<pieces.count, 0..<pieces.count].first { isNumbered($0) && $0.count > 1 || isSaying($0) }
        .map { [$0] } ?? []
    }
    return ranges.map { Hidden.Word(asItStands: text(of: $0, in: pieces)) }
  }

  /// As it was written, with its comma and its points.
  private static func text(of range: Range<Int>, in pieces: [CoveredPiece]) -> String {
    let (first, last) = (pieces[range.lowerBound].raw, pieces[range.upperBound - 1].raw)
    return first.base[first.startIndex..<last.endIndex].split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }

  /// Whether something that isn't written within a number stands before a piece, or it begins a line.
  private static func isParted(_ index: Int, in pieces: [CoveredPiece]) -> Bool {
    // *(555) 010-4728* is one.
    pieces[index].gap.contains {
      ",;:(".contains($0) || $0.isNewline || $0 == ")" && !pieces[index - 1].gap.hasSuffix("(")
    }
  }

  // MARK: Streets

  /// A house number with its street, which is looked for as it stands whatever else was covered with it.
  ///
  /// Nobody can say where the street ends and the town begins, *12 High Street Leeds*, so every way that has a number and
  /// enough of a street counts, the longest first.
  private typealias Street = (range: Range<Int>, number: Int, ways: [Range<Int>])

  /// *12 High Street* has two words with capitals, and *Hauptstraße 12* one that is no label. Labels are words of a street
  /// here, but *Room 12* is none, nor is *14 December*. *2nd* counts as a word with a capital, as in *12 2nd Street*.
  private static func streets(in pieces: [CoveredPiece]) -> [Street] {
    func isLarge(_ index: Int) -> Bool { pieces[index].word?.isLarge == true || pieces[index].isOrdinal }
    func belongs(_ index: Int) -> Bool {
      isLarge(index)
        || pieces[index].word.map { $0.small == "of" || EverydayNames.particles.contains($0.plain) } == true
    }
    func isMonth(_ index: Int) -> Bool { !SaidDate.places(in: ["1", String(pieces[index].raw), "2000"]).isEmpty }
    func isNumber(_ index: Int) -> Bool {
      pieces.indices.contains(index) && pieces[index].isNumber && !pieces[index].isOrdinal
    }
    return pieces.indices.flatMap { number -> [Street] in
      guard pieces[number].raw.wholeMatch(of: /\d{1,4}\p{L}?([-\/]\d{1,3}\p{L}?)?/) != nil,
        !isNumber(number - 1) || isParted(number, in: pieces),
        !isNumber(number + 1) || isParted(number + 1, in: pieces)
      else { return [] }
      var (start, end) = (number, number + 1)
      // No street has more than eight words, but in a page of capitals each of them would belong to it.
      while end < min(pieces.count, number + 9), belongs(end), !isParted(end, in: pieces) { end += 1 }
      while start > max(0, number - 8), belongs(start - 1), !isParted(start, in: pieces),
        start == number || !pieces[start].isAfterPoint
      {
        start -= 1
      }
      var streets: [Street] = []
      // *2. Security Deposit* is a heading.
      if end > number + 1, pieces[number + 1].gap.allSatisfy(\.isWhitespace), !isMonth(number + 1) {
        let ways = (number + 1..<end).filter { isLarge($0) && (number + 1...$0).count(where: isLarge) > 1 }
        if let last = ways.last { streets.append((number..<last + 1, number, ways.reversed().map { number..<$0 + 1 })) }
      }
      // *Bahnhofstr. 3*
      let isBeside =
        pieces[number].gap.allSatisfy(\.isWhitespace) || number > 0 && pieces[number - 1].raw.hasSuffix("str")
      if start < number, isBeside, pieces[number - 1].word?.isLarge == true, !isMonth(number - 1) {
        let ways = (start..<number).filter { first in
          isLarge(first)
            && pieces[first..<number].contains { $0.word.map { $0.isLarge && !$0.mayBeLabel && !$0.isJoining } == true }
        }
        if let first = ways.first { streets.append((first..<number + 1, number, ways.map { $0..<number + 1 })) }
      }
      return streets
    }
  }

  // MARK: Addresses and numbers

  private static func addresses(in pieces: [CoveredPiece]) -> [Piece] {
    pieces.indices.compactMap { index in
      if case .address = pieces[index].kind { (index..<index + 1, Hidden.Word(String(pieces[index].raw))) } else { nil }
    }
  }

  /// The longest rows of pieces with digits, up to a word, a comma, a bracket or the end of the line. From four digits on
  /// they are also looked for without the letters beside them, as *123 456* of *AB 123 456*. Fewer digits only say
  /// something together with letters: *K1A 0B1*, *AB12 CDE*.
  private static func numbers(in pieces: [CoveredPiece], isOnly: Bool) -> [Piece] {
    func letters(_ index: Int, isParted: Bool) -> String? {
      guard !isParted, pieces.indices.contains(index), let word = pieces[index].word else { return nil }
      return word.isShortCapitals && !word.isLabel ? word.plain : nil
    }
    return runs(in: pieces, partedAt: { isParted($0, in: pieces) }) { $0.isNumber }.compactMap { run -> Piece? in
      let number = pieces[run].map(\.raw).joined(separator: " ")
      let before = letters(run.lowerBound - 1, isParted: run.lowerBound > 0 && isParted(run.lowerBound, in: pieces))
      // *P* of *6620 1187 3 P Moffat* belongs to him.
      let isTaken = run.upperBound + 1 < pieces.count && pieces[run.upperBound + 1].word?.mayBeInName == true
      let isPartedAfter = run.upperBound < pieces.count && isParted(run.upperBound, in: pieces)
      let after = letters(run.upperBound, isParted: isPartedAfter || isTaken)
      let whole = [before, number, after].compactMap(\.self).joined(separator: " ")
      if number.count(where: \.isNumber) > 3 {
        return isOnly || !isYearOrTime(number)
          ? (run, Hidden.Word(whole, ways: whole == number ? [number] : [whole, number])) : nil
      }
      guard pieces[run].contains(where: \.isMixed) else { return nil }
      let ways = Set([number, [before ?? "", number].joined(), [number, after ?? ""].joined(), whole])
      let long = ways.filter { $0[...].signs > 4 }.sorted()
      return long.isEmpty ? nil : (run, Hidden.Word(whole, ways: long))
    }
  }

  /// They stand on every other page.
  private static func isYearOrTime(_ number: String) -> Bool {
    number.wholeMatch(of: /(\p{L}+-)?(19|20)\d\d|\d{1,2}[:.]\d\d([AaPp][Mm])?/) != nil
  }

  // MARK: Names

  /// *N O R A  E L L I S* or *N o r a  E l l i s*, as at the top of a letter. Now and then two of the letters are read as
  /// one word. *I N V O I C E* is nobody.
  private static func wideNames(in pieces: [CoveredPiece]) -> [(range: Range<Int>, word: Hidden.Word)] {
    runs(in: pieces) { piece in
      piece.word.map { $0.plain.count == 1 || $0.plain.count == 2 && $0.isLarge } == true
    }.filter { run in
      let words = pieces[run].compactMap(\.word)
      return words.count > 3 && words.count { $0.plain.count == 1 } > 2 && words[0].isLarge
        && !LabelWords.certain.contains(words.map(\.small).joined())
    }.map { run in (run, Hidden.Word(pieces[run].map(\.raw).joined(separator: " "))) }
  }

  /// Words with capitals that stand together, without labels and what joins the words of a sentence. Small ones are
  /// somebody if no dictionary has them.
  private static func names(in pieces: [CoveredPiece], isOnly: Bool, streets: [Street]) -> [Piece] {
    // *Linh Do* and *Priya Das* are two words with capitals and nothing else, and the first is somebody.
    let isPair = pieces.count == 2 && pieces[0].word?.isSomebody == true && pieces[1].word?.isLarge == true
    // *12 High Street, Leeds* has no *Street Leeds* in it.
    let ends = Set(streets.map(\.range.upperBound))
    var runs = runs(in: pieces, partedAt: { ends.contains($0) && isParted($0, in: pieces) }) {
      $0.word?.mayBeInName == true || isPair && $0.word?.isJoining == true
    }
    // Nor has *12 High Street Leeds*: what goes on after a label there is the street.
    runs = runs.compactMap { run in
      guard streets.contains(where: { $0.number + 1 < run.lowerBound && $0.range.contains(run.lowerBound) }) else {
        return run
      }
      let first = run.first { pieces[$0].word.map { !$0.mayBeLabel || $0.isGivenName } == true }
      return first.map { $0..<run.upperBound }
    }
    // *Maria de la Cruz* is one.
    for index in runs.indices.dropFirst().reversed() {
      let between = pieces[runs[index - 1].upperBound..<runs[index].lowerBound]
      guard !between.isEmpty, between.allSatisfy({ $0.word.map { EverydayNames.particles.contains($0.plain) } == true })
      else { continue }
      runs[index - 1] = runs[index - 1].lowerBound..<runs.remove(at: index).upperBound
    }
    runs += self.runs(in: pieces) { $0.word.map { $0.isSmallName || isOnly && $0.isNew } == true }
    return runs.compactMap { name($0, in: pieces, isOnly: isOnly, streets: streets) }
  }

  private static func name(
    _ run: Range<Int>, in pieces: [CoveredPiece], isOnly: Bool, streets: [Street]
  ) -> Piece? {
    let words = pieces[run].compactMap(\.word)
    let before = run.lowerBound > 0 ? pieces[run.lowerBound - 1].word : nil
    // As if nothing else had been covered.
    let isAsked = isAsked(run, in: pieces)
    let isOnly = isOnly || isAsked
    // In the middle of an English sentence only a name has a capital, or what a contract defines: *the Dwelling*.
    let isInside =
      words.count == 1 && EverydayWords.isEnglish(words[0].plain) && !pieces[run.lowerBound].isAfterPoint
      && before.map { !$0.isLarge && $0.plain.count > 1 && (!$0.isArticle || words[0].plain.hasSuffix("s")) } == true
      && pieces.contains { $0.word.map { !$0.isLarge && !$0.isJoining } == true }
    func kind(_ index: Int) -> Hidden.Word.Part.Kind {
      let word = words[index]
      if !word.isLarge && EverydayNames.particles.contains(word.plain) || word.isTitle && words.count > 1 {
        return .between
      }
      // A small one at the beginning can be the rest of a word that was broken at the end of the line before.
      let isRest = word.isSmall && !isOnly && run.lowerBound + index == 0
      if word.isRare && !isRest && !word.isJoining || isOnly && word.isNew { return word.isSmall ? .anywhere : .alone }
      if !word.isLarge { return .paired }
      // A name that is a label too only counts after a title there as well: *Dr Page*, and not *Page 2*.
      if word.mayBeLabel {
        return isOnly && word.isGivenName && !EverydayNames.months.contains(word.small) ? .alone : .paired
      }
      let isNamed = (index == 0 ? before : words[index - 1])?.isTitle == true
      let isOne = words.count == 1 && (word.isGivenName || isInside && word.plain.count > 2)
      let isAlone = isOnly && word.plain.count > 1 || isNamed && word.plain.count > 2 || isOne && !word.isShortCapitals
      return isAlone ? .alone : .paired
    }
    var parts = words.indices.map { Hidden.Word.Part(words[$0].plain, kind($0)) }
    // *the Smiths* are called Smith.
    if words.count == 1, before?.small == "the", words[0].plain.count > 4, words[0].plain.hasSuffix("s") {
      parts = [.init(String(words[0].plain.dropLast()), parts[0].kind)]
    }
    let isSure = before?.isTitle == true || isAsked || parts.contains { $0.kind == .alone || $0.kind == .anywhere }
    // *Card Holder* is a label of two words that can also be names, and *U.S.* is nobody.
    guard
      isSure || words.count > 1 && words.contains(where: { $0.plain.count > 1 && (!$0.mayBeLabel || $0.isGivenName) })
    else { return nil }
    var place = run
    // *48 Ridge Road*, *Lindenallee 9*, but not *4 Exemptions*.
    if isSure || words.count > 1, !words.allSatisfy(\.mayBeLabel),
      let number = streets.map(\.number).first(where: { $0 + 1 == run.lowerBound || $0 == run.upperBound })
        ?? numberBeside(run, in: pieces)
    {
      parts.insert(.init(String(pieces[number].raw), .paired), at: number < run.lowerBound ? 0 : parts.count)
      place = min(number, run.lowerBound)..<max(number + 1, run.upperBound)
    }
    return (place, Hidden.Word(name: text(of: place, in: pieces), parts))
  }

  /// A number of a few digits that stands right before some words or behind them, and says nothing by itself.
  private static func numberBeside(_ run: Range<Int>, in pieces: [CoveredPiece]) -> Int? {
    let (front, back) = (run.lowerBound - 1, run.upperBound)
    func isShort(_ index: Int, _ next: Int, _ gap: Int) -> Bool {
      pieces.indices.contains(index) && pieces[index].isShortNumber && pieces[gap].gap.allSatisfy(\.isWhitespace)
        && !(pieces.indices.contains(next) && pieces[next].isNumber)
    }
    return isShort(front, front - 1, front + 1) ? front : isShort(back, back + 1, back) ? back : nil
  }

  private static func runs(
    in pieces: [CoveredPiece], partedAt isParted: (Int) -> Bool = { _ in false }, where isIn: (CoveredPiece) -> Bool
  ) -> [Range<Int>] {
    var runs: [Range<Int>] = []
    for index in pieces.indices where isIn(pieces[index]) {
      if let last = runs.last, last.upperBound == index, !isParted(index) {
        runs[runs.count - 1] = last.lowerBound..<index + 1
      } else {
        runs.append(index..<index + 1)
      }
    }
    return runs
  }
}
