import Foundation

/// How somebody is called, as it stands in one place, and whether two of these can be the same person.
struct PersonName: Hashable, Sendable {
  struct Part: Hashable, Sendable {
    /// As it is written, without the signs around it.
    let written: String
    /// Only its letters, small and without accents.
    let letters: String
    /// *de*, *la*, *van*
    let isBetween: Bool
    var isInitial: Bool { letters.count == 1 }

    init(_ written: String, isBetween: Bool = false) {
      self.written = written
      letters = Token.small(written).filter { $0.isLetter || $0.isNumber }
      self.isBetween = isBetween
    }
  }

  /// What they are called first comes first, and the family last. *Smith-Jones* is two of them.
  let parts: [Part]
  /// Where the family begins, among the parts. Nil if nobody can say which it is: *MILLER GRACE*, or a single word.
  let family: Int?

  init(given: [String], family: [String]) {
    let (first, last) = (Self.parts(of: given), Self.parts(of: family))
    parts = first + last
    self.family = first.isEmpty || last.isEmpty ? nil : first.count
  }

  /// Words whose order says nothing.
  init(_ words: [String]) {
    parts = Self.parts(of: words)
    family = nil
  }

  private static func parts(of words: [String]) -> [Part] {
    words.flatMap { word -> [Part] in
      let small = Token.small(word)
      if WordKinds.particles.contains(small), words.count > 1 { return [Part(word, isBetween: true)] }
      let pieces = word.split(whereSeparator: { !$0.isLetter && !$0.isNumber && !"'’ʼʻ".contains($0) }).map(String.init)
      // *Al-Sayed*
      return pieces.enumerated().map { index, piece in
        Part(piece, isBetween: index < pieces.count - 1 && WordKinds.particles.contains(Token.small(piece)))
      }.filter { !$0.letters.isEmpty }
    }
  }

  /// Those that say who it is.
  var saying: [Part] { parts.filter { !$0.isBetween } }
  var isWhole: Bool { saying.count { !$0.isInitial } > 1 }
  /// Without initials and without *de la*, for telling who is written best.
  var length: Int { saying.reduce(0) { $0 + ($1.isInitial ? 1 : 10 + $1.letters.count) } }

  private var first: Part? { family == nil ? nil : saying.first }

  /// Whether all of this can be a part of how somebody else is called: *A. Miller* and *Miller, Anna* of *Anna Rosa Miller*, but
  /// not *Rosa Miller*, because that is what another one would be called first.
  func fits(into whole: PersonName) -> Bool {
    var rest = whole.saying
    let mine = saying.sorted { $0.letters.count > $1.letters.count }
    guard mine.contains(where: { !$0.isInitial }) else { return false }
    for part in mine {
      let index =
        rest.firstIndex { part.isInitial ? $0.letters.first == part.letters.first : $0.letters == part.letters }
        // *N* of the whole one is *Nora* here.
        ?? rest.firstIndex { $0.isInitial && $0.letters.first == part.letters.first && part.letters.count > 1 }
      guard let index else { return false }
      rest.remove(at: index)
    }
    if let first, let other = whole.first, isWhole, whole.isWhole {
      return first.isInitial || other.isInitial
        ? first.letters.first == other.letters.first : first.letters == other.letters
    }
    return true
  }

  static func == (one: PersonName, other: PersonName) -> Bool {
    one.saying.map(\.letters) == other.saying.map(\.letters) && one.family == other.family
  }
  func hash(into hasher: inout Hasher) { hasher.combine(saying.map(\.letters)) }
}
